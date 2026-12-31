#!/usr/bin/env bash
set -euo pipefail

if [ -z "${VPS_HOST:-}" ]; then
  echo "VPS_HOST secret missing!"
  exit 1
fi

VPS_IPV4=$(getent ahostsv4 "$VPS_HOST" 2>/dev/null | awk '{print $1; exit}' || true)
TARGET_HOST="${VPS_IPV4:-$VPS_HOST}"
mkdir -p ~/.ssh

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "ssh_unreachable=false"
    echo "deployed=false"
  } >> "$GITHUB_OUTPUT"
fi

# Pre-flight TCP :22 check so an Azure runner on a blackholed route hands off cleanly
# to the fallback runner job without marking the workflow failed.
TCP_OK=0
for probe in 1 2 3; do
  if timeout 12 bash -c "</dev/tcp/$TARGET_HOST/22" 2>/dev/null; then
    TCP_OK=1
    break
  fi
  echo "TCP port 22 pre-flight timed out ($probe/3) from this runner..."
  sleep 5
done

if [ "$TCP_OK" != "1" ]; then
  if [ "${IS_FALLBACK:-0}" = "1" ]; then
    echo "::error::Port 22 unreachable from fallback runner VM."
    exit 1
  fi
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
      echo "ssh_unreachable=true"
      echo "deployed=false"
    } >> "$GITHUB_OUTPUT"
  fi
  echo "::warning::Port 22 unreachable from primary runner VM; handing off cleanly to fallback runner."
  exit 0
fi

if [ -n "${VPS_SSH_KNOWN_HOSTS:-}" ]; then
  printf "%s\n" "$VPS_SSH_KNOWN_HOSTS" >> ~/.ssh/known_hosts
elif [ "$TARGET_HOST" = "187.127.158.6" ]; then
  echo "187.127.158.6 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA9JXaqglmqtpCrsKSePZ53+kqP9shNoramlFVsUd8JL" >> ~/.ssh/known_hosts
else
  echo "::error::Unpinned VPS host $TARGET_HOST — configure VPS_SSH_KNOWN_HOSTS secret."
  exit 1
fi
test -s ~/.ssh/known_hosts || { echo "Missing pinned SSH host key"; exit 1; }

CM_SOCK="/tmp/cm-2a-$$"
SSH_OPTS="-4 -o BatchMode=yes -o ConnectTimeout=25 -o StrictHostKeyChecking=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=6 -o ControlMaster=auto -o ControlPersist=300 -o ControlPath=${CM_SOCK}"
cleanup() {
  ssh -O exit -o "ControlPath=${CM_SOCK}" "root@$TARGET_HOST" >/dev/null 2>&1 || true
}
trap cleanup EXIT

run_ssh_retry() {
  local desc="$1"
  shift
  for attempt in 1 2 3; do
    echo ">>> $desc (attempt $attempt/3)..."
    if "$@" 2>/tmp/ssh_step.err; then
      return 0
    fi
    cat /tmp/ssh_step.err
    echo "SSH step failed ($desc), retrying in 5s..."
    sleep 5
  done
  ERR_OUT=$(tail -n 12 /tmp/ssh_step.err /tmp/keyscan.err 2>/dev/null | tr '\r' ' ' | sed ':a;N;$!ba;s/\n/ | /g' | cut -c1-1000)
  echo "::error::2A_FAILED ($desc) on $TARGET_HOST: $ERR_OUT"
  return 1
}

run_ssh_retry "Preparing VPS directory & pre-deploy rollback snapshot" \
  ssh $SSH_OPTS "root@$TARGET_HOST" '
    set -e
    mkdir -p /root/shamiit-master/.prev_cfg /root/shamiit-master/volumes/web /root/shamiit-master/volumes/uploads /root/shamiit-master/volumes/seo_cache /root/shamiit-master/volumes/assets/nginx_domains /root/shamiit-master/volumes/assets/backups /root/shamiit-master/volumes/assets/campus_images /root/shamiit-master/volumes/snippets /root/shamiit-master/volumes/functions
    chown -R 1001:1001 /root/shamiit-master/volumes/uploads /root/shamiit-master/volumes/assets /root/shamiit-master/volumes/seo_cache || true
    if [ -f /root/shamiit-master/docker-compose.yml ]; then
      cp /root/shamiit-master/docker-compose.yml /root/shamiit-master/.prev_cfg/docker-compose.yml
    fi
    if docker image inspect shamiit-master-api:latest >/dev/null 2>&1; then
      docker tag shamiit-master-api:latest shamiit-master-api:previous
      echo "Tagged running shamiit-master-api:latest -> :previous for instant rollback"
    fi
    touch /root/shamiit-master/.backend_deploy_active
  '

for attempt in 1 2 3; do
  echo ">>> Streaming infra manifests & extracting cleanly (attempt $attempt/3)..."
  if cat infra-manifests.tar.gz | ssh $SSH_OPTS "root@$TARGET_HOST" '
    set -e
    cd /root/shamiit-master
    tar -xzf -
    find /root/shamiit-master -type f -name "*.sh" -exec chmod +x {} +
    find /root/shamiit-master -type f \( -name "*.sh" -o -name "*.sql" -o -name "*.conf" -o -name "*.yml" -o -name "*.yaml" \) -exec sed -i "s/\r$//" {} +
    if [ ! -f .env ]; then
      echo ">>> Bootstrapping production .env with unique secrets & signed Supabase JWT keys..."
      python3 scripts/bootstrap_env.py
    else
      python3 scripts/bootstrap_env.py --ensure-missing
    fi
  '; then
    break
  fi
  [ "$attempt" -eq 3 ] && exit 1
  sleep 5
done

for attempt in 1 2 3; do
  echo ">>> Streaming pre-built master-api Docker image into VPS Docker daemon (attempt $attempt/3)..."
  if gunzip -c master-api-image.tar.gz | ssh $SSH_OPTS "root@$TARGET_HOST" 'docker load'; then
    break
  fi
  [ "$attempt" -eq 3 ] && exit 1
  sleep 5
done

run_ssh_retry "Starting/updating backend & Supabase services without building on VPS" \
  ssh $SSH_OPTS "root@$TARGET_HOST" 'bash /root/shamiit-master/scripts/vps_cd_backend.sh'

run_ssh_retry "Running post-deploy offline unit smoke checks (live destructive E2E gated behind RUN_PROD_E2E=true)" \
  ssh $SSH_OPTS "root@$TARGET_HOST" '
    set -e
    docker exec -e TESTING=1 -e PYTHONPATH=/app shamiit-master-api python -m pytest tests/test_master_security_unit.py tests/test_critic_hardening_suite.py tests/test_module_rbac_enforcement_unit.py tests/test_collab_editor_unit.py tests/test_cloudflare_saas_unit.py tests/test_vault_google_oauth.py -v
    if [ "'"${RUN_PROD_E2E:-false}"'" = "true" ]; then
      echo ">>> Running explicit staging/live E2E suite (RUN_PROD_E2E=true)..."
      docker exec shamiit-master-api touch /tmp/.shamiit_e2e_running >/dev/null 2>&1 || true
      set +e
      docker exec -e TESTING=1 -e PYTHONPATH=/app shamiit-master-api python -m pytest tests/test_website_cms.py tests/test_partner_activation_flow.py tests/test_central_identity_payment_sms_hub.py tests/test_master_e2e.py -v
      TEST_EC1=$?
      docker exec -e TESTING=1 -e PYTHONPATH=/app shamiit-master-api python -m pytest tests/test_partner_onboarding_lifecycle_e2e.py tests/test_dynamic_plans_currencies_deadlines.py tests/test_payment_gateway_priority_and_zoho_e2e.py tests/test_mfa_and_org_isolation_security.py tests/test_partner_archive_restore_and_domain_isolation.py tests/test_notifications_deep_links_e2e.py tests/test_support_tickets_e2e.py tests/test_blog_comments_and_seo.py tests/test_work_leads_and_kpis.py tests/test_gap_fixes_e2e.py tests/test_critic_fixes_and_perf.py tests/test_user_stats_and_documents_e2e.py -v
      TEST_EC3=$?
      docker exec -e TESTING=1 -e PYTHONPATH=/app shamiit-master-api python -m pytest tests/test_all_master_endpoints_exhaustive.py -v
      TEST_EC2=$?
      docker exec shamiit-master-api rm -f /tmp/.shamiit_e2e_running >/dev/null 2>&1 || true
      TEST_EC=$((TEST_EC1 != 0 ? TEST_EC1 : (TEST_EC3 != 0 ? TEST_EC3 : TEST_EC2)))
      set -e
      echo ">>> Purging post-E2E synthetic test rows & flushing SSR cache (test_exit=${TEST_EC})..."
      cd /root/shamiit-master
      PG_PW=$(grep "^POSTGRES_PASSWORD=" .env | head -n1 | cut -d= -f2- | tr -d "\r\n")
      docker exec -i -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 < /root/shamiit-master/database/cleanup_synthetic_e2e_data.sql
      docker exec shamiit-master-redis sh -c "redis-cli -a \"\$REDIS_PASSWORD\" --no-auth-warning --scan --pattern \"seo_ssr:*\" | xargs -r redis-cli -a \"\$REDIS_PASSWORD\" --no-auth-warning del" >/dev/null 2>&1 || true
      exit $TEST_EC
    fi
  '

run_ssh_retry "Finalizing backend deploy marker" \
  ssh $SSH_OPTS "root@$TARGET_HOST" 'rm -f /root/shamiit-master/.backend_deploy_active'

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "deployed=true" >> "$GITHUB_OUTPUT"
fi
