# Copyright (c) Microsoft. All rights reserved.
# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

import logging
import os
import uuid
from typing import Annotated
from urllib.parse import urlsplit

import httpx
from agent_framework import Agent, MCPStreamableHTTPTool
from agent_framework.foundry import FoundryChatClient
from agent_framework.openai import OpenAIChatCompletionClient
from agent_framework_foundry_hosting import ResponsesHostServer
from azure.ai.agentserver.core import get_request_context
from azure.identity import DefaultAzureCredential
from azure.identity.aio import DefaultAzureCredential as AsyncDefaultAzureCredential
from dotenv import load_dotenv

# Load environment variables from .env file
load_dotenv()

_CHAT_COMPLETION_ALLOWED_OPTIONS = frozenset(
    {
        "allow_multiple_tool_calls",
        "frequency_penalty",
        "instructions",
        "logit_bias",
        "logprobs",
        "max_completion_tokens",
        "max_tokens",
        "n",
        "parallel_tool_calls",
        "presence_penalty",
        "response_format",
        "seed",
        "stop",
        "temperature",
        "tool_choice",
        "tools",
        "top_logprobs",
        "top_p",
    }
)


def _filter_chat_completion_options(_request, options: dict):
    return {k: v for k, v in options.items() if k in _CHAT_COMPLETION_ALLOWED_OPTIONS}


def _resolve_openai_v1_base_url(project_endpoint: str) -> str:
    openai_endpoint = os.getenv("AZURE_OPENAI_ENDPOINT")
    if openai_endpoint:
        return f"{openai_endpoint.rstrip('/')}/openai/v1/"
    parts = urlsplit(project_endpoint)
    return f"{parts.scheme}://{parts.netloc}/openai/v1/"


def _create_client(model_name: str):
    project_endpoint = os.getenv("FOUNDRY_PROJECT_ENDPOINT") or os.getenv("AZURE_AI_PROJECT_ENDPOINT")
    if not project_endpoint:
        raise RuntimeError(
            "Project endpoint is not configured. Set FOUNDRY_PROJECT_ENDPOINT or AZURE_AI_PROJECT_ENDPOINT."
        )

    if model_name.lower().startswith("gpt-oss-"):
        credential = AsyncDefaultAzureCredential()

        async def token_provider() -> str:
            token = await credential.get_token("https://cognitiveservices.azure.com/.default")
            return token.token

        return OpenAIChatCompletionClient(
            model=model_name,
            base_url=_resolve_openai_v1_base_url(project_endpoint),
            api_key=token_provider,
        )

    return FoundryChatClient(
        project_endpoint=project_endpoint,
        model=model_name,
        credential=DefaultAzureCredential(),
    )


def _private_tools() -> list[MCPStreamableHTTPTool]:
    """The spike's private MCP tool (experiment 06), when MCP_SERVER_URL is set; reached over our own network."""
    mcp_server_url = os.getenv("MCP_SERVER_URL")
    if not mcp_server_url:
        return []
    return [MCPStreamableHTTPTool(name="private_tools", url=mcp_server_url, load_prompts=False, request_timeout=60)]


async def _agent_identity_headers() -> dict[str, str]:
    """A token of this agent's own Entra identity for Foundry, and the platform's call ID, which a container must
    forward on every call to Foundry services; without it the other agent refuses the request (experiment 07)."""
    credential = AsyncDefaultAzureCredential()
    async with credential:
        token = await credential.get_token("https://ai.azure.com/.default")
    return {"Authorization": f"Bearer {token.token}", **get_request_context().platform_headers()}


async def ask_peer_agent(
    question: Annotated[str, "The question for the peer agent, in plain words."],
) -> str:
    """Ask the peer agent a question through Foundry and return its answer (experiment 07)."""
    # Through the peer's Foundry endpoint with this agent's own identity, never pod to pod: Foundry routes, authorizes
    # and traces the call (Learn: concepts/hosted-agent-own-aks-architecture-resources, interaction flow).
    async with httpx.AsyncClient(timeout=120) as http_client:
        response = await http_client.post(
            os.environ["PEER_AGENT_URL"], headers=await _agent_identity_headers(), json={"input": question}
        )
    if response.status_code >= 400:
        logging.getLogger("peer_agent").warning("Peer agent HTTP %s: %s", response.status_code, response.text[:500])
        return f"The peer agent call failed: HTTP {response.status_code} {response.text[:300]}"
    body = response.json()
    texts = [
        part.get("text", "")
        for item in body.get("output", []) or []
        for part in item.get("content", []) or []
        if part.get("type") == "output_text"
    ]
    if texts:
        return " ".join(texts)
    item_types = [item.get("type") for item in body.get("output", []) or []]
    logging.getLogger("peer_agent").warning(
        "Peer agent returned no text: status=%s items=%s error=%s", body.get("status"), item_types, body.get("error")
    )
    return (
        f"The peer agent returned no text (status {body.get('status')}, items {item_types}, error {body.get('error')})."
    )


async def ask_order_desk(
    question: Annotated[str, "The question for the order desk, e.g. 'What is the reference code of order 42?'"],
) -> str:
    """Ask the order desk agent over A2A (Foundry's A2A endpoint) and return its answer (experiment 08)."""
    # One A2A v1.0 JSON-RPC SendMessage through Foundry, with this agent's identity; the A2A SDK's client does the same
    # with more features (streaming, task polling).
    request = {
        "jsonrpc": "2.0",
        "id": str(uuid.uuid4()),
        "method": "SendMessage",
        "params": {
            "message": {"messageId": str(uuid.uuid4()), "role": "ROLE_USER", "parts": [{"text": question}]},
            "configuration": {"returnImmediately": False},
        },
    }
    headers = {**await _agent_identity_headers(), "A2A-Version": "1.0"}
    async with httpx.AsyncClient(timeout=120) as http_client:
        response = await http_client.post(os.environ["ORDER_DESK_A2A_URL"], headers=headers, json=request)
    if response.status_code >= 400:
        logging.getLogger("order_desk").warning("Order desk HTTP %s: %s", response.status_code, response.text[:500])
        return f"The order desk call failed: HTTP {response.status_code} {response.text[:300]}"
    body = response.json()
    # HTTP 200 alone is not success in JSON-RPC: read the error object first.
    if "error" in body:
        logging.getLogger("order_desk").warning("Order desk error: %s", body["error"])
        return f"The order desk returned an error: {body['error']}"
    task = body.get("result", {}).get("task", {})
    texts = [part.get("text", "") for artifact in task.get("artifacts", []) for part in artifact.get("parts", [])]
    return (
        " ".join(text for text in texts if text) or f"The order desk answered with no text (task {task.get('status')})."
    )


def _peer_tools() -> list:
    """The peer agents as tools: the order desk over A2A (ORDER_DESK_A2A_URL, experiment 08), and any hosted agent
    over its Responses endpoint (PEER_AGENT_URL, experiment 07)."""
    tools = []
    if os.getenv("ORDER_DESK_A2A_URL"):
        tools.append(ask_order_desk)
    if os.getenv("PEER_AGENT_URL"):
        tools.append(ask_peer_agent)
    return tools


def main():
    model_name = os.getenv("AZURE_AI_MODEL_DEPLOYMENT_NAME") or os.getenv("FOUNDRY_MODEL_NAME")
    if not model_name:
        raise RuntimeError(
            "Model deployment name is not configured. Set AZURE_AI_MODEL_DEPLOYMENT_NAME or FOUNDRY_MODEL_NAME."
        )

    is_chat_completion_model = model_name.lower().startswith("gpt-oss-")
    client = _create_client(model_name)

    agent = Agent(
        client=client,
        instructions=os.getenv("SYSTEM_PROMPT", "You are a friendly assistant. Keep your answers brief."),
        tools=[*_private_tools(), *_peer_tools()],
        default_options=None if is_chat_completion_model else {"store": False},
    )

    server = ResponsesHostServer(
        agent,
        prepare_options=_filter_chat_completion_options if is_chat_completion_model else None,
    )
    server.run()


if __name__ == "__main__":
    main()
