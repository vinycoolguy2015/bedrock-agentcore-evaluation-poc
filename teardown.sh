#!/bin/bash
set -euo pipefail

#==============================================================================
# Bedrock AgentCore Evaluation PoC - Teardown
#
# Removes all deployed resources (agent + evaluation).
#==============================================================================

AGENT_NAME="${AGENT_NAME:-PoCEvalAgent}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}/${AGENT_NAME}"

echo "============================================================"
echo "  Bedrock AgentCore Evaluation PoC - Teardown"
echo "============================================================"
echo ""

if [[ ! -d "${PROJECT_DIR}" ]]; then
    echo "  ERROR: Project not found at ${PROJECT_DIR}"
    exit 1
fi

read -p "  Delete ALL resources (agent + evaluation)? (yes/no): " CONFIRM
if [[ "${CONFIRM}" != "yes" ]]; then
    echo "  Aborted."
    exit 0
fi

cd "${PROJECT_DIR}"

echo ""
echo "[1/2] Removing resources from config..."
agentcore remove all --yes 2>/dev/null || agentcore remove all

echo ""
echo "[2/2] Destroying AWS resources..."
agentcore deploy -y

echo ""
echo "============================================================"
echo "  TEARDOWN COMPLETE"
echo "============================================================"
echo ""
echo "  To remove the local project directory:"
echo "    rm -rf ${PROJECT_DIR}"
echo ""
