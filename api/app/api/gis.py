"""
GIS Routing Proxy & Geospatial Helpers (Master Control Plane)
===========================================================
Provides Redis-cached OSRM route geometry proxy for shared fleet / campus map screens.
"""

from __future__ import annotations

import hashlib
import json

import httpx
from fastapi import APIRouter, Depends, Query

from app.cache.redis_client import get_redis
from app.middleware.auth import get_current_user, require_module_rbac

router = APIRouter(tags=["GIS Routing"], dependencies=[Depends(require_module_rbac(
        read_keys=("platform.offices.crud.read", "platform.dashboard.read"),
        create_keys=("platform.offices.crud.create",),
        update_keys=("platform.offices.crud.update",),
    ))])
@router.get("/route-geometry")
async def get_route_geometry(waypoints: str = Query(...), user=Depends(get_current_user)):
    """
    High-Performance OSRM Route Geometry Proxy with Redis Caching (24h TTL).
    Accepts waypoints string format: "lon1,lat1;lon2,lat2;lon3,lat3".
    Returns GeoJSON route coordinates array.
    """
    clean_wp = (waypoints or "").strip()
    if not clean_wp:
        return {"success": False, "coordinates": []}

    redis_key = f"gis:route_geom:{hashlib.md5(clean_wp.encode()).hexdigest()}"
    r = get_redis()
    if r:
        try:
            cached = await r.get(redis_key)
            if cached:
                return {"success": True, "cached": True, "coordinates": json.loads(cached)}
        except Exception:
            pass

    endpoints = [
        f"https://router.project-osrm.org/route/v1/driving/{clean_wp}?overview=full&geometries=geojson",
        f"https://routing.openstreetmap.de/routed-car/route/v1/driving/{clean_wp}?overview=full&geometries=geojson",
    ]

    async with httpx.AsyncClient(
        timeout=10.0,
        headers={"User-Agent": "SHAMIIT-GIS/1.0 (+https://shamiit.com)"},
    ) as client:
        for url in endpoints:
            try:
                res = await client.get(url)
                if res.status_code == 200:
                    data = res.json()
                    routes = data.get("routes", [])
                    if routes:
                        coords = routes[0].get("geometry", {}).get("coordinates", [])
                        if coords:
                            if r:
                                try:
                                    await r.setex(redis_key, 86400, json.dumps(coords))
                                except Exception:
                                    pass
                            return {"success": True, "cached": False, "coordinates": coords}
            except Exception:
                continue

    return {"success": False, "coordinates": []}
