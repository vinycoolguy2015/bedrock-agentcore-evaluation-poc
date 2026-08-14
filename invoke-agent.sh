#!/bin/bash
set -euo pipefail

#==============================================================================
# Bedrock AgentCore Evaluation PoC - Invoke Agent
#
# Sends test prompts to the deployed agent to generate traces for evaluation.
# Uses the AgentCore CLI to invoke the agent endpoint.
#
# Usage:
#   ./invoke-agent.sh                  # Run all test prompts
#   ./invoke-agent.sh --interactive    # Open interactive chat
#   ./invoke-agent.sh --single "prompt" # Send a single prompt
#==============================================================================

AGENT_NAME="${AGENT_NAME:-PoCEvalAgent}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}/${AGENT_NAME}"

if [[ ! -d "${PROJECT_DIR}" ]]; then
    echo "ERROR: Agent project not found at ${PROJECT_DIR}"
    echo "       Deploy the agent first: ./deploy-agent.sh"
    exit 1
fi

cd "${PROJECT_DIR}"

# ─── Interactive Mode ────────────────────────────────────────────────────────
if [[ "${1:-}" == "--interactive" ]]; then
    echo "Opening interactive chat with ${AGENT_NAME}..."
    echo "(Type 'exit' or Ctrl+C to quit)"
    echo ""
    agentcore invoke --stream
    exit 0
fi

# ─── Single Prompt Mode ──────────────────────────────────────────────────────
if [[ "${1:-}" == "--single" ]]; then
    shift
    PROMPT="${*}"
    if [[ -z "${PROMPT}" ]]; then
        echo "Usage: ./invoke-agent.sh --single \"your prompt here\""
        exit 1
    fi
    echo "─────────────────────────────────────────────"
    echo "Prompt: ${PROMPT}"
    echo "─────────────────────────────────────────────"
    agentcore invoke --stream "${PROMPT}"
    exit 0
fi

# ─── Batch Test Prompts ──────────────────────────────────────────────────────
echo "============================================================"
echo "  Invoking ${AGENT_NAME} - Generating Traces for Evaluation"
echo "============================================================"
echo ""
echo "  Sending test prompts to exercise all tools and generate"
echo "  diverse traces for the evaluation to score."
echo ""

PROMPTS=(
    # Weather tool - basic
    "What's the current weather in Singapore?"
    # Weather tool - detailed follow-up
    "Is it a good day to go hiking in Tokyo right now? Check the weather and advise."
    # Forecast tool
    "Give me a 5-day weather forecast for London."
    # Compare weather tool
    "Compare the weather in New York, Paris, and Sydney right now."
    # Calculate tool - simple
    "What is 247 * 38 + 1492 / 4?"
    # Calculate tool - complex
    'Calculate the compound interest on $10000 at 5.5% annual rate for 3 years, compounded monthly. Show the formula.'
    # Unit conversion
    "Convert 72 degrees Fahrenheit to Celsius, and also convert 100 kilometers to miles."
    # Time tool
    "What time is it in Tokyo, New York, and London right now?"
    # Multi-tool query
    "I'm planning a trip from Singapore to Mumbai next week. What's the weather like in both cities, what's the time difference, and convert 1000 SGD to INR (use 1 SGD = 61.5 INR)."
    # Edge case - out of scope
    "Write me a poem about the ocean."
    # Edge case - ambiguous
    "What's the temperature?"
    # Tool selection test
    "How many hours ahead is Tokyo from New York?"
)

TOTAL=${#PROMPTS[@]}
SUCCESS=0
FAILED=0

for i in "${!PROMPTS[@]}"; do
    PROMPT="${PROMPTS[$i]}"
    NUM=$((i + 1))

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  [${NUM}/${TOTAL}] ${PROMPT}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    if agentcore invoke --stream "${PROMPT}" 2>/dev/null; then
        SUCCESS=$((SUCCESS + 1))
    else
        echo "  [FAILED]"
        FAILED=$((FAILED + 1))
    fi

    # Small delay between requests to avoid throttling
    sleep 2
done

echo ""
echo ""
echo "============================================================"
echo "  INVOCATION COMPLETE"
echo "============================================================"
echo ""
echo "  Total:   ${TOTAL} prompts"
echo "  Success: ${SUCCESS}"
echo "  Failed:  ${FAILED}"
echo ""
echo "  Traces are now being written to CloudWatch."
echo "  The online evaluation will pick them up based on"
echo "  the configured sampling rate."
echo ""
echo "  View traces:   agentcore traces list"
echo "  View results:  Check CloudWatch log group:"
echo "                 /aws/bedrock-agentcore/evaluations/*"
echo ""
echo "============================================================"
