"""A private MCP tool: order details that only this server knows, reachable only through its private endpoint, so a
correct answer proves the agent reached it over the private network (experiment 06). Hosted on Azure Functions Flex
Consumption as a self-hosted MCP server (stateless streamable HTTP at /mcp)."""

import os

import uvicorn
from mcp.server.mcpserver import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from starlette.applications import Starlette

ORDERS = {
    "42": "Order 42: 3 items, shipped on 2026-12-16, expected delivery 2026-12-19.",
    "43": "Order 43: 1 item, waiting for payment.",
}

mcp = MCPServer("private-tools")


@mcp.tool()
def get_order_details(order_number: str) -> str:
    """Return the status and contents of an order, given its number."""
    return ORDERS.get(order_number.strip(), f"Order {order_number} does not exist.")


def allowed_hosts() -> list[str]:
    """Behind the Functions host the Host header is the app's own name; the SDK's default accepts only localhost."""
    hosts = ["127.0.0.1:*", "localhost:*"]
    if os.environ.get("WEBSITE_HOSTNAME"):
        hosts.append(os.environ["WEBSITE_HOSTNAME"])
    return hosts


def http_app() -> Starlette:
    return mcp.streamable_http_app(
        stateless_http=True,
        transport_security=TransportSecuritySettings(
            enable_dns_rebinding_protection=True, allowed_hosts=allowed_hosts()
        ),
    )


if __name__ == "__main__":
    uvicorn.run(http_app(), host="127.0.0.1", port=int(os.environ.get("FUNCTIONS_CUSTOMHANDLER_PORT", "8000")))
