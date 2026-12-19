"""The order desk: a native A2A v1.0 agent that returns the reference code of an order. It calls no model, so the A2A
exchange itself is what the sample shows. Hosted by Foundry on your AKS cluster through the A2A passthrough (preview),
with the azure-ai-agentserver-a2a adapter; based on its hello-world sample."""

import os
import re

os.environ.setdefault("OTEL_INSTRUMENTATION_A2A_SDK_ENABLED", "false")

from a2a.helpers import new_task_from_user_message, new_text_message, new_text_part
from a2a.server.agent_execution import AgentExecutor, RequestContext
from a2a.server.events import EventQueue
from a2a.server.tasks import TaskUpdater
from a2a.types import AgentCapabilities, AgentCard, AgentInterface, AgentSkill, TaskState
from a2a.utils.errors import TaskNotCancelableError
from azure.ai.agentserver.a2a import A2AAgentServerHost
from azure.ai.agentserver.core import AgentConfig

# The sample's data: what only the order desk knows.
REFERENCE_CODES = {"42": "PELICAN-4410", "43": "HERON-2217"}


def answer(question: str) -> str:
    """Find an order number in the question and return its reference code."""
    order_numbers = re.findall(r"\d+", question)
    if not order_numbers:
        return "Which order? Give me an order number."
    order_number = order_numbers[0]
    reference_code = REFERENCE_CODES.get(order_number)
    if reference_code is None:
        return f"Order {order_number} is not known to the order desk."
    return f"The reference code of order {order_number} is {reference_code}."


def message_text(context: RequestContext) -> str:
    if context.message is None:
        return ""
    return " ".join(part.text for part in context.message.parts if getattr(part, "text", None))


class OrderDeskExecutor(AgentExecutor):
    async def execute(self, context: RequestContext, event_queue: EventQueue) -> None:
        task = context.current_task
        if task is None:
            if context.message is None:
                raise ValueError("A2A request did not contain a message")
            task = new_task_from_user_message(context.message)
            await event_queue.enqueue_event(task)

        updater = TaskUpdater(event_queue=event_queue, task_id=task.id, context_id=task.context_id)
        await updater.add_artifact(parts=[new_text_part(text=answer(message_text(context)), media_type="text/plain")])
        await updater.update_status(state=TaskState.TASK_STATE_COMPLETED, message=new_text_message("Done"))

    async def cancel(self, context: RequestContext, event_queue: EventQueue) -> None:
        del context, event_queue
        raise TaskNotCancelableError(message="Order lookups are immediate and cannot be cancelled")


agent_url = os.environ.get("A2A_AGENT_URL", f"http://localhost:{AgentConfig.from_env().port}/a2a")
card = AgentCard(
    name="Order desk",
    description="Returns the reference code of an order.",
    version="1.0.0",
    default_input_modes=["text/plain"],
    default_output_modes=["text/plain"],
    capabilities=AgentCapabilities(),
    supported_interfaces=[AgentInterface(protocol_binding="JSONRPC", protocol_version="1.0", url=agent_url)],
    skills=[
        AgentSkill(
            id="order_reference_code",
            name="Order reference code",
            description="Returns the reference code of an order, given its number.",
            input_modes=["text/plain"],
            output_modes=["text/plain"],
            tags=["orders"],
            examples=["What is the reference code of order 42?"],
        )
    ],
)
host = A2AAgentServerHost(agent_card=card, agent_executor=OrderDeskExecutor())

if __name__ == "__main__":
    host.run()
