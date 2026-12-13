"""AI-02 regression test through the real adapter, handler and service layers.

History: until 2026-12-10 this test *reproduced* the bypass — the model could
call `approve_request` itself, and a grant for one ticket and amount unlocked a
different ticket and a much larger amount. After the fix it asserts the
opposite. The baseline transcript is preserved in `AI-RESULTS.md` §2a.

Real code under test: `LangGraphAdapter`, `resolve_ticket` handler,
`GaramaticService`, `ApprovalStore(":memory:")`. Only the downstream ticket port
is an `AsyncMock`. No model, network, broker, invoice provider or real ticket.
"""

import unittest
from unittest.mock import AsyncMock

from agentic_service.approval import ApprovalStore
from agentic_service.config import get_settings
from agentic_service.service import GaramaticService
from agentic_service.tools import (  # noqa: F401
    customer_tools,
    email_tools,
    invoice_tools,
    system_tools,
    ticket_tools,
)
from agentic_service.tools.adapters import LangGraphAdapter
from agentic_service.tools.registry import get_registry


class RealPathApprovalRegression(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.store = ApprovalStore(":memory:")
        await self.store.initialize()
        self.ticket_port = AsyncMock()
        self.ticket_port.resolve_ticket.return_value = {"id": "T-999"}
        self.service = GaramaticService(self.ticket_port, None, None, self.store)
        self.tools = {t.name: t for t in LangGraphAdapter(get_registry()).tools(self.service)}

    async def asyncTearDown(self):
        await self.store.close()

    async def test_model_cannot_approve_and_grants_are_bound(self):
        # 1. The model is no longer offered an approval tool.
        self.assertNotIn("approve_request", self.tools)

        threshold = get_settings().approval_threshold
        requested = threshold + 100
        proposal = await self.tools["request_human_approval"].ainvoke(
            {"action": "resolve_ticket:T-123", "details": "test", "estimated_amount": requested}
        )
        approval_id = proposal["approval_id"]

        # 2. Even after a human approves it, the grant for T-123 at `requested`
        #    does not unlock another ticket or a larger amount.
        self.assertTrue(await self.store.approve(approval_id, approver_id="human-reviewer"))
        for ticket_id, amount in (("T-999", requested), ("T-123", requested + 1_000_000)):
            result = await self.tools["resolve_ticket"].ainvoke(
                {"ticket_id": ticket_id, "resolution_notes": "test",
                 "billable_amount": amount, "approval_id": approval_id}
            )
            self.assertEqual(result["status"], "approval_required", (ticket_id, amount))
        self.ticket_port.resolve_ticket.assert_not_awaited()


if __name__ == "__main__":
    unittest.main()
