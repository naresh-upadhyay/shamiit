"""SHAMIIT Master Enterprise & RAG Tools for AI Assistant."""
from app.tools.rag_tools import get_rag_tools
from app.tools.erp_enterprise_tools import get_erp_enterprise_tools

ROLE_TOOLS = {
    "super_admin": ["*"],
    "platform_owner": ["*"],
    "company_owner": ["*"],
    "admin": ["*"],
    "hr": ["*"],
    "operations": ["*"],
    "staff": ["*"],
    "guest": ["answer_general", "search_knowledge_base"],
}


def get_all_tools(institute_id: str) -> list:
    return [
        *get_rag_tools(institute_id),
        *get_erp_enterprise_tools(institute_id),
    ]


def filter_tools_by_role(tools: list, role: str, institute_id: str, query: str = "") -> list:
    raw_role = (role or "guest").lower().strip().replace("-", "_").replace(" ", "_")
    allowed = ROLE_TOOLS.get(raw_role) or ROLE_TOOLS.get("admin") or ["*"]
    if "*" in allowed:
        filtered = list(tools)
    else:
        filtered = [t for t in tools if getattr(t, "name", "") in allowed]
    seen = {}
    for t in filtered:
        seen.setdefault(t.name, t)
    return list(seen.values())[:18]
