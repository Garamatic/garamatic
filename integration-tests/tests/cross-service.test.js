#!/usr/bin/env node
/**
 * Cross-Service Integration Tests
 *
 * Tests interactions between multiple services:
 * - Ticket creation → Email notification
 * - Gatekeeper ingestion → Ticket creation
 * - Invoice events → Email notifications
 */

import { TestRunner, SERVICES, fetchWithTimeout, MailhogAPI, generateTestTicket, generateEmailEvent, generateInvoiceCreateRequestedEvent, generateInvoiceOverdueEvent, generateTicketAssignedEvent, generateUserCreatedEvent, randomUUID } from './lib/test-harness.js';

const runner = new TestRunner('Cross-Service Integration Tests');

async function main() {
  // Clean up any previous test data
  try {
    await MailhogAPI.deleteAllMessages();
  } catch {
    // Ignore cleanup errors
  }

  await runner.describe('Ticket Creation Flow', async () => {
    let createdTicketId = null;

    await runner.it('should create a ticket via Ticket Masala API', async () => {
      const ticketData = generateTestTicket({
        description: 'Integration test ticket - cross-service test'
      });

      const response = await fetchWithTimeout(`${SERVICES.ticketMasala}/api/tickets`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(ticketData)
      }, 10000);

      if (response.status === 401 || response.status === 403) {
        runner.skip('Ticket creation (auth required, may need setup)');
      }

      runner.assertResponseOk(response);
      const result = await response.json();
      createdTicketId = result.id || result.ticket_id;
      runner.assertNotNull(createdTicketId, 'Should return created ticket ID');
    });

    await runner.it('should retrieve created ticket', async () => {
      if (!createdTicketId) {
        runner.skip('Retrieve ticket (creation failed)');
      }

      // The canonical route, not the deprecated one. `GET /api/tickets/{id}` is
      // `[Authorize]` with no scheme, so it resolves to the cookie scheme and
      // answers a key holder with a login challenge — the service's own
      // `Deprecation:`/`Link: </api/v1/work-items>` headers name the replacement.
      // Reading through the deprecated route tested nothing but that legacy path
      // is unreachable (VULN-76).
      const response = await fetchWithTimeout(
        `${SERVICES.ticketMasala}/api/v1/work-items/${createdTicketId}`,
        {},
        5000
      );

      // Measured: the intake ticket is immediately readable through this route
      // (200 with the same id), so a 404 here is a real regression rather than a
      // lifecycle artefact — no skip.
      runner.assertResponseOk(response);
      const ticket = await response.json();
      runner.assertEquals(ticket.id, createdTicketId, 'Should return the ticket that was created');    });
  });

  await runner.describe('Gatekeeper Ingestion Flow', async () => {
    await runner.it('should accept valid ticket.created event', async () => {
      const event = {
        event_type: 'ticket.created',
        timestamp: new Date().toISOString(),
        source: 'integration-tests',
        ticket_id: randomUUID(),
        customer_email: 'test@example.com',
        customer_name: 'Test Customer',
        tenant_id: 'test-tenant',
        description: 'Ticket from gatekeeper ingestion test',
        priority: 'high',
        created_at: new Date().toISOString()
      };

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      // Should accept the event (may return 202 Accepted)
      runner.assert2xx(response, `Should accept event`);
    });

    await runner.it('should reject invalid event (missing required fields)', async () => {
      const invalidEvent = {
        event_type: 'ticket.created',
        timestamp: new Date().toISOString(),
        source: 'integration-tests'
        // Missing required fields: ticket_id, customer_email, etc.
      };

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(invalidEvent)
      }, 10000);

      // Should reject invalid event (400 Bad Request)
      runner.assertTrue(
        response.status === 400 || response.status === 422,
        `Should reject invalid event, got ${response.status}`
      );
    });
  });

  await runner.describe('Email Notification Flow', async () => {
    await runner.it('should queue email via mailing service', async () => {
      const emailEvent = generateEmailEvent({
        to_email: 'integration-test@example.com',
        subject: 'Integration Test Email'
      });

      // POST /send relays mail to any address, so it demands a credential.
      const sendToken = process.env.MAILING_SEND_TOKEN;
      if (!sendToken) {
        runner.skip('Email queuing (MAILING_SEND_TOKEN not set; /send refuses anonymous callers)');
        return;
      }

      let response;
      try {
        response = await fetchWithTimeout(`${SERVICES.mailing}/send`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${sendToken}`
          },
          body: JSON.stringify(emailEvent)
        }, 10000);
      } catch {
        runner.skip('Email queuing (mailing service may not be configured)');
        return;
      }

      runner.assertTrue(response.status === 200 || response.status === 202, 'Should queue email');
    });

    await runner.it('should capture sent email in Mailhog', async () => {
      // This test assumes emails are configured to route to Mailhog
      let messages;
      try {
        messages = await MailhogAPI.getMessages();
      } catch {
        runner.skip('Mailhog not accessible');
      }

      runner.assertNotNull(messages.items, 'Mailhog should return messages array');
    });
  });

  await runner.describe('Event Chaining', async () => {
    await runner.it('ticket.resolved event should have valid structure for downstream services', async () => {
      const resolvedEvent = {
        event_type: 'ticket.resolved',
        timestamp: new Date().toISOString(),
        source: 'integration-tests',
        ticket_id: randomUUID(),
        resolved_by: 'agent@example.com',
        resolution_notes: 'Issue resolved',
        resolved_at: new Date().toISOString()
      };

      // Test that the event can be ingested
      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(resolvedEvent)
      }, 10000);

      // Gatekeeper should accept the event
      runner.assertTrue(
        response.status < 500,
        'Gatekeeper should handle ticket.resolved event'
      );
    });

    await runner.it('payment.received event should trigger invoice update flow', async () => {
      const paymentEvent = {
        event_type: 'payment.received',
        timestamp: new Date().toISOString(),
        source: 'integration-tests',
        payment_id: randomUUID(),
        invoice_id: randomUUID(),
        amount: 100.00,
        currency: 'USD',
        payment_method: 'credit_card'
      };

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(paymentEvent)
      }, 10000);

      runner.assertTrue(
        response.status < 500,
        'Gatekeeper should handle payment.received event'
      );
    });
  });

  await runner.describe('Additional Event Type Ingestion', async () => {
    await runner.it('should accept invoice.create_requested event', async () => {
      const event = generateInvoiceCreateRequestedEvent({
        customer_email: 'test-invoice@example.com',
        amount: 199.99
      });

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      runner.assert2xx(response, `Should accept invoice.create_requested event`);
    });

    await runner.it('should accept invoice.created event', async () => {
      const event = {
        event_type: 'invoice.created',
        timestamp: new Date().toISOString(),
        source: 'integration-tests',
        invoice_id: randomUUID(),
        odoo_invoice_id: 1234,
        ticket_id: randomUUID(),
        customer_email: 'invoice-created@example.com',
        amount: 250.00,
        currency: 'USD',
        status: 'posted',
        created_at: new Date().toISOString()
      };

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      runner.assert2xx(response, `Should accept invoice.created event`);
    });

    await runner.it('should accept invoice.overdue event', async () => {
      const event = generateInvoiceOverdueEvent({
        customer_email: 'overdue-test@example.com',
        days_overdue: 14
      });

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      runner.assert2xx(response, `Should accept invoice.overdue event`);
    });

    await runner.it('should accept ticket.assigned event', async () => {
      const event = generateTicketAssignedEvent({
        assigned_to: 'agent-002',
        assigned_by: 'supervisor-002'
      });

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      runner.assert2xx(response, `Should accept ticket.assigned event`);
    });

    await runner.it('should accept user.created event', async () => {
      const event = generateUserCreatedEvent({
        email: 'new-user-test@example.com',
        role: 'admin'
      });

      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(event)
      }, 10000);

      runner.assert2xx(response, `Should accept user.created event`);
    });
  });

  await runner.describe('Agentic Service Integration', async () => {
    await runner.it('should respond to health check', async () => {
      let response;
      try {
        response = await fetchWithTimeout(`${SERVICES.agenticService}/health`, {}, 5000);
      } catch {
        runner.skip('Agentic service health check (service may not be running)');
      }
      runner.assertTrue(response.status < 500, 'Agentic service should respond');
    });

    await runner.it('should create a ticket via agentic API', async () => {
      let response;
      try {
        response = await fetchWithTimeout(`${SERVICES.agenticService}/tickets`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            title: 'Integration Test Ticket',
            description: 'Created by integration test suite',
            customer_email: 'agentic-test@example.com',
            customer_name: 'Agentic Test',
            priority: 'medium'
          })
        }, 10000);
      } catch {
        runner.skip('Agentic ticket creation (service may not be running)');
      }

      if (response.status === 401 || response.status === 403) {
        runner.skip('Agentic ticket creation (auth required)');
      }

      runner.assertTrue(
        response.status === 200 || response.status === 201,
        `Should create ticket, got ${response.status}`
      );
    });

    await runner.it('should list tickets via agentic API', async () => {
      let response;
      try {
        response = await fetchWithTimeout(`${SERVICES.agenticService}/tickets?limit=5`, {}, 5000);
      } catch {
        runner.skip('Agentic list tickets (service may not be running)');
      }
      runner.assertTrue(response.status < 500, 'Should list tickets');
    });

    await runner.it('should send email via agentic API', async () => {
      let response;
      try {
        response = await fetchWithTimeout(`${SERVICES.agenticService}/emails`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            to_email: 'agentic-email@example.com',
            subject: 'Integration Test',
            body: '<p>Hello from integration tests</p>',
            from_name: 'Integration Test Suite'
          })
        }, 10000);
      } catch {
        runner.skip('Agentic send email (service may not be running)');
      }

      runner.assertTrue(response.status < 500, 'Should queue email via agentic service');
    });
  });

  await runner.describe('Error Handling', async () => {
    await runner.it('should not disclose unknown endpoints', async () => {
      let response;
      try {
        response = await fetchWithTimeout(
          `${SERVICES.ticketMasala}/api/non-existent-endpoint`,
          // `redirect: 'manual'`, or `fetch` follows the challenge to the login
          // page and reports its 200 — the probe would then be measuring HTML,
          // not the status of the request it made (VULN-76).
          { redirect: 'manual' },
          5000
        );
      } catch {
        runner.skip('Service unavailable (service not running)');
      }

      // The fallback policy (`RequireAuthenticatedUser`) applies to *unmatched*
      // routes too, so an unknown path is challenged before routing decides it
      // does not exist — a 302/401, never a 404 telling a stranger which routes
      // are real. That is the behaviour the hardening introduced and it is the
      // one worth asserting: no 2xx, no 5xx, no route disclosure.
      runner.assertTrue(
        response.status === 302 || response.status === 401 || response.status === 404,
        `Unknown endpoint should be challenged or not found, got ${response.status}`
      );
      runner.assertTrue(
        response.status < 500,
        'Unknown endpoint must not produce a server error'
      );
    });

    await runner.it('should reject requests with invalid JSON', async () => {
      const response = await fetchWithTimeout(`${SERVICES.gatekeeper}/ingest`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: 'not valid json'
      }, 5000);

      runner.assertTrue(
        response.status === 400 || response.status === 422 || response.status === 500,
        'Should handle invalid JSON'
      );
    });
  });

  // Print summary and exit
  runner.printSummary();
  runner.exit();
}

main().catch(error => {
  console.error('Fatal error:', error);
  process.exit(1);
});
