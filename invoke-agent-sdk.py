"""
Invoke the deployed AgentCore agent programmatically using the AWS SDK (boto3).

This is an alternative to the AgentCore CLI for invoking the agent.
Useful for integration testing or automated trace generation.

Usage:
    export AGENT_RUNTIME_ARN="arn:aws:bedrock-agentcore:us-east-1:123456789:runtime/PoCEvalAgent/endpoint/DEFAULT"
    python invoke-agent-sdk.py

    # Or pass prompts as arguments:
    python invoke-agent-sdk.py "What's the weather in Tokyo?"
"""

import json
import sys
import uuid
import time

import boto3


def invoke_agent(client, agent_arn: str, prompt: str, session_id: str = None) -> str:
    """Invoke an AgentCore Runtime agent and return the response."""
    if session_id is None:
        session_id = str(uuid.uuid4())

    payload = json.dumps({"prompt": prompt}).encode()

    response = client.invoke_agent_runtime(
        agentRuntimeArn=agent_arn,
        runtimeSessionId=session_id,
        payload=payload,
        qualifier="DEFAULT",
    )

    content = []
    for chunk in response.get("response", []):
        content.append(chunk.decode("utf-8"))

    return json.loads("".join(content)) if content else "No response"


def main():
    import os

    agent_arn = os.environ.get("AGENT_RUNTIME_ARN")
    if not agent_arn:
        print("ERROR: Set AGENT_RUNTIME_ARN environment variable.")
        print("       Find it with: agentcore status")
        print()
        print('  export AGENT_RUNTIME_ARN="arn:aws:bedrock-agentcore:REGION:ACCOUNT:runtime/NAME/endpoint/DEFAULT"')
        sys.exit(1)

    client = boto3.client("bedrock-agentcore")

    # If prompts provided as arguments, use those
    if len(sys.argv) > 1:
        prompts = [" ".join(sys.argv[1:])]
    else:
        # Default test prompts that exercise all tools
        prompts = [
            "What's the current weather in Singapore?",
            "Give me a 3-day forecast for Berlin.",
            "Calculate sqrt(144) + 2^10",
            "Convert 30 Celsius to Fahrenheit",
            "What time is it in Tokyo and New York?",
            "Compare weather in London, Paris, and Rome.",
            "If I run 5km in 23 minutes, what's my pace in minutes per mile?",
        ]

    print(f"Invoking agent: {agent_arn}")
    print(f"Sending {len(prompts)} prompt(s)...\n")

    # Use a single session for multi-turn conversation
    session_id = str(uuid.uuid4())

    for i, prompt in enumerate(prompts, 1):
        print(f"{'─' * 60}")
        print(f"[{i}/{len(prompts)}] {prompt}")
        print(f"{'─' * 60}")

        try:
            response = invoke_agent(client, agent_arn, prompt, session_id)
            print(f"\n{response}\n")
        except Exception as e:
            print(f"\nERROR: {e}\n")

        if i < len(prompts):
            time.sleep(2)

    print(f"\n{'═' * 60}")
    print(f"Done. {len(prompts)} traces generated for session: {session_id}")
    print(f"{'═' * 60}")


if __name__ == "__main__":
    main()
