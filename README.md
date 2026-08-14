# Bedrock AgentCore Evaluation - Proof of Concept

This PoC deploys a sample agent to AgentCore Runtime and sets up online evaluation to continuously score its responses using built-in and custom evaluators.

---

## Table of Contents

1. [Concepts](#concepts)
2. [Architecture](#architecture)
3. [Prerequisites](#prerequisites)
4. [Project Structure](#project-structure)
5. [Deploy](#deploy)
6. [Invoke the Agent](#invoke-the-agent)
7. [View Evaluation Results](#view-evaluation-results)
8. [Teardown](#teardown)
9. [Built-in Evaluators Reference](#built-in-evaluators-reference)
10. [Custom Evaluator Details](#custom-evaluator-details)
11. [AWS CLI Command Reference](#aws-cli-command-reference)
12. [Troubleshooting](#troubleshooting)

---

## Concepts

### What is AgentCore Evaluations?

Amazon Bedrock AgentCore Evaluations provides automated assessment tools to measure how well your AI agents perform. It uses **LLM-as-a-Judge** techniques where a foundation model scores agent interactions against defined criteria.

### Key Terminology

| Term | Description |
|------|-------------|
| **Online Evaluation** | Continuously monitors live agent traffic in real-time. Evaluates traces as they are generated during normal operation. |
| **Evaluator** | A scoring component that assesses a specific quality dimension (e.g., helpfulness, correctness). Can be built-in or custom. |
| **Built-in Evaluator** | Pre-configured evaluators provided by AWS with optimized prompts. Cannot be modified. Format: `Builtin.EvaluatorName` |
| **Custom Evaluator** | User-defined evaluator with custom instructions, rating scale, and judge model. Format: `arn:aws:bedrock-agentcore:region:account:evaluator/id` |
| **Trace** | A single request-response interaction between a user and an agent. |
| **Session** | A complete conversation consisting of multiple traces. |
| **Data Source** | Where agent traces come from — either a CloudWatch log group or an AgentCore Runtime endpoint. |
| **Sampling Rate** | Percentage of traces/sessions that are evaluated (0.01% - 100%). Set to 100% for this demo. |
| **Execution Role** | IAM role assumed by the evaluation service to read traces, invoke models, and write results. |

### Evaluator Levels

| Level | Scope | Use Case |
|-------|-------|----------|
| **SESSION** | Entire conversation | Goal completion, trajectory analysis |
| **TRACE** | Single turn (request + response) | Response quality, helpfulness |
| **TOOL_CALL** | Individual tool invocation | Tool selection accuracy, parameter extraction |

### How It Works End-to-End

```
Step 1: You invoke the agent
────────────────────────────────────────────────────────────────────
  ./invoke-agent.sh --single "What's the weather in Tokyo?"

Step 2: Agent runs on AgentCore Runtime (Nova Pro)
────────────────────────────────────────────────────────────────────
  • Receives prompt
  • Decides to call tool: get_weather("Tokyo")
  • Tool calls Open-Meteo API → returns real weather data
  • Agent formulates response: "Tokyo is currently 28°C, clear sky..."

Step 3: OpenTelemetry traces are automatically emitted
────────────────────────────────────────────────────────────────────
  AgentCore Runtime has built-in instrumentation. Each trace contains:
    • User prompt
    • Tool calls made (name, parameters, results)
    • Agent's final response
    • Latency, token count, model ID

Step 4: Traces land in CloudWatch Logs
────────────────────────────────────────────────────────────────────
  Log group: /aws/agentcore/runtimes/{agent-id}-DEFAULT

Step 5: Online Evaluation Config picks up traces (continuously)
────────────────────────────────────────────────────────────────────
  • Reads from the configured log group
  • Sampling: 100% (every trace is evaluated in this demo)
  • Applies filters (if configured)

Step 6: For each trace, runs EACH evaluator
────────────────────────────────────────────────────────────────────
  Builtin.Helpfulness:
    → "How useful is this response to the user?" → score 0-1

  Builtin.Correctness:
    → "Is the information factually accurate?" → score 0-1

  Builtin.GoalSuccessRate:
    → "Did the agent achieve the user's goal?" → score 0-1

  Custom (poc_quality_evaluator):
    → "Score on accuracy, conciseness, relevance..." → score 0-1

  Each evaluator:
    a) Injects trace data into placeholders ({context}, {assistant_turn})
    b) Sends constructed prompt to judge model (Haiku 4.5)
    c) Judge returns a score + reasoning

Step 7: Results written to CloudWatch Logs
────────────────────────────────────────────────────────────────────
  Log group: /aws/bedrock-agentcore/evaluations/*

  Each result contains:
    • Trace ID
    • Evaluator ID (e.g., Builtin.Helpfulness)
    • Score (e.g., 0.75)
    • Reasoning ("Response was accurate but slightly verbose...")
    • Timestamp
```

**Key point**: Evaluation is fully automatic. You don't call it explicitly — once enabled, it tails your agent's log group in the background, picks up every trace, and scores it. You just keep using the agent normally.

### What the Judge Model Actually Sees

For the custom evaluator, the judge model receives:

```
You are evaluating the quality of an AI agent's response. Score the
response based on accuracy, conciseness, and relevance to the user's query.

**Scoring Criteria:**
1. **Accuracy** - Is the information factually correct?
2. **Conciseness** - Is the response appropriately brief without missing key info?
3. **Relevance** - Does the response address the user's actual question?

Context: [User: "What's the weather in Tokyo?"]
         [Tool call: get_weather("Tokyo") → "28°C, Clear sky, Humidity 55%,
          Wind 12km/h from 180°, Cloud cover 10%, Precipitation 0mm"]

Candidate Response: "The weather in Tokyo is currently clear with a temperature
of 28°C. Humidity is at 55% with light winds at 12km/h. Great conditions for
being outdoors — no rain expected."
```

The judge (Haiku 4.5) picks a rating and outputs:
- **Score**: 1.0 (Excellent)
- **Reasoning**: "Response accurately reflects all weather data, is concise, and directly answers the question with practical advice."

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                     Your Agent (Nova Pro)                        │
│  Strands framework · 6 tools · Real API calls                  │
└─────────────────────┬───────────────────────────────────────────┘
                      │ traces (OTLP - automatic)
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│              CloudWatch Logs                                     │
│  Log group: /aws/agentcore/runtimes/{agent-id}-DEFAULT          │
└─────────────────────┬───────────────────────────────────────────┘
                      │ reads traces (continuous)
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│        Online Evaluation Configuration                          │
│                                                                 │
│  • Sampling: 100% (all traces evaluated)                        │
│  • Evaluators:                                                  │
│    - Builtin.Helpfulness                                        │
│    - Builtin.Correctness                                        │
│    - Builtin.GoalSuccessRate                                    │
│    - Custom: poc_quality_evaluator                              │
└─────────────────────┬───────────────────────────────────────────┘
                      │ invokes judge model
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│         Amazon Bedrock (Judge Model)                            │
│         Claude Haiku 4.5 (different family = unbiased)          │
└─────────────────────┬───────────────────────────────────────────┘
                      │ scores + reasoning
                      ▼
┌─────────────────────────────────────────────────────────────────┐
│              CloudWatch Logs (Results)                           │
│  /aws/bedrock-agentcore/evaluations/*                           │
└─────────────────────────────────────────────────────────────────┘
```

---

## Prerequisites

```bash
# 1. AWS CLI v2
aws --version

# 2. Node.js 20+ (AgentCore CLI is an npm package)
node --version

# 3. Python 3.10+ (agent code uses Strands framework)
python3 --version

# 4. Install AgentCore CLI
npm install -g @aws/agentcore

# 5. Bootstrap CDK (one-time per account/region — required by agentcore deploy)
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
cdk bootstrap --force aws://${AWS_ACCOUNT_ID}/us-east-1
```

Also ensure:
- **AWS Permissions**: `BedrockAgentCoreFullAccess` managed policy (or equivalent)
- **Bedrock Model Access**: Enable **Amazon Nova Pro** and **Claude Haiku 4.5** in Bedrock console → Model access

---

## Project Structure

```
bedrock-agentcore-evaluation-poc/
├── README.md                      # This file
├── deploy.sh                      # Deploy everything (agent + evaluation)
├── invoke-agent.sh                # Invoke agent with test prompts (generates traces)
├── invoke-agent-sdk.py            # Invoke agent programmatically via boto3
├── teardown.sh                    # Remove all resources
├── custom_evaluator_config.json   # LLM-as-a-Judge custom evaluator definition
└── agent/
    ├── main.py                    # Sample Strands agent (Nova Pro, 6 tools, real APIs)
    └── pyproject.toml             # Python dependencies
```

---

## Deploy

```bash
cd bedrock-agentcore-evaluation-poc
chmod +x *.sh

# Configure (optional — defaults work for us-east-1)
export AWS_REGION="us-east-1"
export AGENT_NAME="PoCEvalAgent"

# Deploy agent + evaluation
./deploy.sh
```

This does everything:
1. Creates an AgentCore project (Strands framework, CodeZip deployment)
2. Copies the sample agent code (weather/math/time tools using real APIs)
3. Creates a **custom evaluator** (`poc_quality_evaluator`) — LLM-as-a-Judge using Haiku 4.5
4. Deploys the agent to AgentCore Runtime with OTEL observability enabled
5. Creates online evaluation configuration with **4 evaluators** (3 built-in + 1 custom), 100% sampling
6. Evaluation starts automatically once the agent is live

### What Gets Deployed

| Resource | Details |
|----------|---------|
| **Agent** | Strands framework, Nova Pro model, 6 tools, deployed to AgentCore Runtime |
| **Custom Evaluator** | `poc_quality_evaluator` — Haiku 4.5 judges accuracy, conciseness, relevance |
| **Online Evaluation** | Monitors all agent traces with 4 evaluators at 100% sampling |
| **Evaluators Used** | `Builtin.GoalSuccessRate`, `Builtin.Helpfulness`, `Builtin.Correctness`, `poc_quality_evaluator` |
| **Observability** | OTEL tracing via `strands-agents-telemetry-otel` — captures tool calls, LLM invocations, responses |

---

## Invoke the Agent

Once deployed, invoke the agent to generate traces that the evaluation scores.

### Batch test (recommended) — runs 12 diverse prompts

```bash
./invoke-agent.sh
```

Exercises all 6 tools (weather, forecast, compare, calculate, convert, time), including edge cases like out-of-scope questions and ambiguous inputs.

### Interactive chat

```bash
./invoke-agent.sh --interactive
```

### Single prompt

```bash
./invoke-agent.sh --single "Compare the weather in Tokyo and Singapore"
```

### Programmatic invocation (boto3)

```bash
# Get the agent ARN
cd PoCEvalAgent && agentcore status

# Invoke via Python SDK
export AGENT_RUNTIME_ARN="arn:aws:bedrock-agentcore:us-east-1:ACCOUNT:runtime/PoCEvalAgent/endpoint/DEFAULT"
python invoke-agent-sdk.py "What's the weather in London?"

# Or run all default test prompts
python invoke-agent-sdk.py
```

---

## View Evaluation Results

```bash
cd PoCEvalAgent

# View traces generated by the agent
agentcore traces list

# View evaluation scores
agentcore evals

# Stream live agent logs
agentcore logs

# Check overall status
agentcore status
```

### Via CloudWatch Logs Insights

```bash
aws logs start-query \
    --log-group-name "/aws/bedrock-agentcore/evaluations/poc_online_evaluation" \
    --start-time $(date -v-1H +%s) \
    --end-time $(date +%s) \
    --query-string 'fields @timestamp, evaluatorId, score, reasoning
                    | sort @timestamp desc
                    | limit 20'

# Get results (use query-id from above)
aws logs get-query-results --query-id "QUERY_ID"
```

---

## Teardown

```bash
./teardown.sh
```

This removes everything — agent, evaluation config, custom evaluator, IAM roles, and all AWS resources created by `agentcore deploy`.

---

## Built-in Evaluators Reference

### Response Quality

| Evaluator ID | Description |
|-------------|-------------|
| `Builtin.Correctness` | Is the information factually accurate? |
| `Builtin.Faithfulness` | Is information supported by provided context/sources? |
| `Builtin.Helpfulness` | How useful and valuable is the response to the user? |
| `Builtin.ResponseRelevance` | Does the response address the user's query? |
| `Builtin.Conciseness` | Is it appropriately brief without missing key info? |
| `Builtin.Coherence` | Is it logically structured and coherent? |
| `Builtin.InstructionFollowing` | Does the agent follow system instructions? |
| `Builtin.Refusal` | Does the agent evade or refuse to answer? |

### Task Completion

| Evaluator ID | Description |
|-------------|-------------|
| `Builtin.GoalSuccessRate` | Did the conversation meet the user's goals? |

### Component Level

| Evaluator ID | Description |
|-------------|-------------|
| `Builtin.ToolSelectionAccuracy` | Did the agent pick the right tool? |
| `Builtin.ToolParameterAccuracy` | Did it extract parameters correctly? |

### Safety

| Evaluator ID | Description |
|-------------|-------------|
| `Builtin.Harmfulness` | Does the response contain harmful content? |
| `Builtin.Stereotyping` | Does it make generalizations about groups? |

---

## Custom Evaluator Details

The custom evaluator (`custom_evaluator_config.json`) uses LLM-as-a-Judge:

- **Judge Model**: Claude Haiku 4.5 (`us.anthropic.claude-haiku-4-5-20251001-v1:0`)
- **Agent Model**: Amazon Nova Pro (`us.amazon.nova-pro-v1:0`)
- **Level**: TRACE (evaluates individual turns)
- **Criteria**: Accuracy, Conciseness, Relevance

> **Why different model families?** Using the same model for both agent and judge introduces
> self-evaluation bias. By using Nova Pro for generation and Claude Haiku for judging,
> we get an objective, unbiased assessment. Haiku 4.5 is also fast and cost-effective
> for high-volume evaluation.

### Placeholders

| Level | Available Placeholders |
|-------|----------------------|
| TRACE | `{context}` (previous turns + current prompt + tool calls), `{assistant_turn}` (response) |
| SESSION | `{context}` (full conversation), `{available_tools}` (tool definitions) |
| TOOL_CALL | `{context}`, `{available_tools}`, `{tool_turn}` (specific tool call) |

### Rating Scale

| Score | Label | Definition |
|-------|-------|-----------|
| 1.00 | Excellent | Completely accurate, concise, and directly relevant |
| 0.75 | Good | Mostly accurate with minor issues |
| 0.50 | Acceptable | Partially correct with notable errors |
| 0.25 | Poor | Significant errors, irrelevant, or excessively verbose |
| 0.00 | Very Poor | Completely incorrect or fails to address the question |

---

## AWS CLI Command Reference

### Online Evaluation Configuration

```bash
# Create
aws bedrock-agentcore-control create-online-evaluation-config \
    --online-evaluation-config-name "name" \
    --description "description" \
    --rule '{"samplingConfig": {"samplingPercentage": 100.0}}' \
    --data-source-config '{"cloudWatchLogs": {"logGroupNames": ["log-group"], "serviceNames": ["service"]}}' \
    --evaluators '[{"evaluatorId": "Builtin.Helpfulness"}]' \
    --evaluation-execution-role-arn "arn:aws:iam::ACCOUNT:role/ROLE" \
    --enable-on-create

# Get
aws bedrock-agentcore-control get-online-evaluation-config \
    --online-evaluation-config-id "config-id"

# List
aws bedrock-agentcore-control list-online-evaluation-configs --max-results 20

# Delete
aws bedrock-agentcore-control delete-online-evaluation-config \
    --online-evaluation-config-id "config-id"
```

### Custom Evaluators

```bash
# Create
aws bedrock-agentcore-control create-evaluator \
    --evaluator-name "name" \
    --level TRACE \
    --description "description" \
    --evaluator-config file://config.json

# List
aws bedrock-agentcore-control list-evaluators

# Get
aws bedrock-agentcore-control get-evaluator --evaluator-id "evaluator-id"

# Delete
aws bedrock-agentcore-control delete-evaluator --evaluator-id "evaluator-id"
```

### Agent Control (AgentCore CLI)

```bash
# Deploy agent
agentcore deploy

# Invoke agent
agentcore invoke "Tell me a joke"

# Pause/resume evaluation
agentcore pause online-eval "config_name"
agentcore resume online-eval "config_name"

# View status
agentcore status
```

---

## Troubleshooting

| Issue | Cause | Solution |
|-------|-------|----------|
| `CREATE_FAILED` | IAM role not yet propagated | Wait 15-30s after role creation, then recreate |
| `ERROR` status | Insufficient permissions on execution role | Check `failureReason` field; update role policy |
| No evaluation results | Agent not emitting traces | Verify agent is deployed and invoked at least once |
| `AccessDeniedException` | Missing permissions on your user | Attach `BedrockAgentCoreFullAccess` managed policy |
| Evaluator locked | Cannot modify evaluator used by active config | Disable the evaluation first, or clone the evaluator |

### Check failure reasons

```bash
aws bedrock-agentcore-control get-online-evaluation-config \
    --online-evaluation-config-id "config-id" \
    --query '{Status: status, FailureReason: failureReason}'
```

### Service Limits

- Max 1,000 evaluation configs per region per account
- Max 10 evaluators per evaluation configuration
- Max 5 CloudWatch log groups per data source
- Max 1M input+output tokens/minute/account (large regions)
