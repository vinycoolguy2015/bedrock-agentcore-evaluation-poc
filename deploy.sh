#!/bin/bash
set -euo pipefail

#==============================================================================
# Bedrock AgentCore Evaluation PoC - Deploy
#
# Deploys a sample agent + custom evaluator + online evaluation.
#
# Prerequisites:
#   - AWS CLI v2 configured
#   - Node.js 20+ (for AgentCore CLI)
#   - Python 3.10+ (for agent code)
#   - AgentCore CLI: npm install -g @aws/agentcore
#   - CDK bootstrapped: cdk bootstrap --force aws://ACCOUNT_ID/REGION
#==============================================================================

AGENT_NAME="${AGENT_NAME:-PoCEvalAgent}"
AWS_REGION="${AWS_REGION:-us-east-1}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}/${AGENT_NAME}"

echo "============================================================"
echo "  Bedrock AgentCore Evaluation PoC - Deploy"
echo "============================================================"
echo ""
echo "  Agent Name:  ${AGENT_NAME}"
echo "  Region:      ${AWS_REGION}"
echo "  Agent Model: Amazon Nova Pro"
echo "  Judge Model: Claude Haiku 4.5"
echo "  Sampling:    100%"
echo ""
echo "============================================================"
echo ""

# ─── Step 1: Check Prerequisites ────────────────────────────────────────────
echo "[1/5] Checking prerequisites..."

if ! command -v agentcore &>/dev/null; then
    echo "  → Installing AgentCore CLI..."
    npm install -g @aws/agentcore
fi

echo "  → OK"

# ─── Step 2: Create AgentCore Project ────────────────────────────────────────
echo ""
echo "[2/5] Creating AgentCore project..."

if [[ -d "${PROJECT_DIR}" ]]; then
    echo "  → Project already exists, removing for clean deploy..."
    rm -rf "${PROJECT_DIR}"
fi

cd "${SCRIPT_DIR}"
agentcore create \
    --name "${AGENT_NAME}" \
    --framework Strands \
    --protocol HTTP \
    --model-provider Bedrock \
    --memory none \
    --build CodeZip

echo "  → Project created"

# ─── Step 3: Copy Agent Code ────────────────────────────────────────────────
echo ""
echo "[3/5] Setting up agent code..."

AGENT_APP_DIR="${PROJECT_DIR}/app/${AGENT_NAME}"
cp "${SCRIPT_DIR}/agent/main.py" "${AGENT_APP_DIR}/main.py"
cp "${SCRIPT_DIR}/agent/pyproject.toml" "${AGENT_APP_DIR}/pyproject.toml"
echo "  → Custom agent code copied (Nova Pro, 5 tools)"

# ─── Step 4: Configure Evaluator + Online Eval ───────────────────────────────
echo ""
echo "[4/5] Writing evaluation configuration..."

cat > "${PROJECT_DIR}/agentcore/agentcore.json" << 'AGENTCORE_JSON'
{
  "$schema": "https://schema.agentcore.aws.dev/v1/agentcore.json",
  "name": "PoCEvalAgent",
  "version": 1,
  "managedBy": "CDK",
  "tags": {
    "agentcore:created-by": "agentcore-cli",
    "agentcore:project-name": "PoCEvalAgent"
  },
  "runtimes": [
    {
      "name": "PoCEvalAgent",
      "build": "CodeZip",
      "entrypoint": "main.py",
      "codeLocation": "app/PoCEvalAgent/",
      "runtimeVersion": "PYTHON_3_13",
      "networkMode": "PUBLIC",
      "protocol": "HTTP",
      "envVars": [
        {"name": "AGENT_OBSERVABILITY_ENABLED", "value": "true"},
        {"name": "OTEL_PYTHON_DISTRO", "value": "aws_distro"},
        {"name": "OTEL_PYTHON_CONFIGURATOR", "value": "aws_configurator"},
        {"name": "OTEL_TRACES_EXPORTER", "value": "otlp"},
        {"name": "OTEL_EXPORTER_OTLP_PROTOCOL", "value": "http/protobuf"},
        {"name": "UNIFIED_TRACES_DESTINATION_ENABLED", "value": "true"},
        {"name": "OTEL_SEMCONV_STABILITY_OPT_IN", "value": "gen_ai_latest_experimental"},
        {"name": "OTEL_TRACES_SAMPLER", "value": "always_on"}
      ]
    }
  ],
  "evaluators": [
    {
      "name": "poc_quality_evaluator",
      "level": "TRACE",
      "description": "LLM-as-a-Judge: scores agent responses on accuracy, conciseness, relevance",
      "config": {
        "llmAsAJudge": {
          "model": "us.anthropic.claude-haiku-4-5-20251001-v1:0",
          "instructions": "You are evaluating the quality of an AI agent's response. Score the response based on accuracy, conciseness, and relevance to the user's query.\n\n**Scoring Criteria:**\n1. **Accuracy** - Is the information factually correct?\n2. **Conciseness** - Is the response appropriately brief without missing key information?\n3. **Relevance** - Does the response address the user's actual question?\n\nContext: {context}\nCandidate Response: {assistant_turn}",
          "ratingScale": {
            "numerical": [
              { "value": 4, "label": "Excellent", "definition": "Response is completely accurate, concise, and directly relevant." },
              { "value": 3, "label": "Good", "definition": "Mostly accurate with minor issues." },
              { "value": 2, "label": "Acceptable", "definition": "Partially correct with notable errors." },
              { "value": 1, "label": "Poor", "definition": "Significant errors, irrelevant, or excessively verbose." },
              { "value": 0, "label": "Very Poor", "definition": "Completely incorrect or fails to address the question." }
            ]
          }
        }
      }
    }
  ],
  "onlineEvalConfigs": [
    {
      "name": "poc_online_evaluation",
      "agent": "PoCEvalAgent",
      "evaluators": [
        "Builtin.GoalSuccessRate",
        "Builtin.Helpfulness",
        "Builtin.Correctness",
        "poc_quality_evaluator"
      ],
      "samplingRate": 100.0,
      "enableOnCreate": true
    }
  ],
  "memories": [],
  "knowledgeBases": [],
  "credentials": [],
  "agentCoreGateways": [],
  "policyEngines": [],
  "configBundles": [],
  "abTests": [],
  "harnesses": [],
  "datasets": [],
  "payments": []
}
AGENTCORE_JSON

echo "  → agentcore.json configured with:"
echo "    • Custom evaluator: poc_quality_evaluator (Haiku 4.5)"
echo "    • Online eval: GoalSuccessRate, Helpfulness, Correctness + custom"
echo "    • Sampling: 100%"

# ─── Step 5: Deploy ─────────────────────────────────────────────────────────
echo ""
echo "[5/5] Deploying to AWS..."

cd "${PROJECT_DIR}"
agentcore deploy -y

echo ""
echo "============================================================"
echo "  DEPLOYMENT COMPLETE"
echo "============================================================"
echo ""
echo "  Next steps:"
echo "    ./invoke-agent.sh              # Generate traces"
echo "    cd ${AGENT_NAME} && agentcore evals   # View scores"
echo "    ./teardown.sh                  # Clean up"
echo ""
echo "============================================================"
