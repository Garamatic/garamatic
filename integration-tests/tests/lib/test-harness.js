/**
 * Integration Test Harness
 * Shared utilities for all integration tests
 */

import { randomUUID, createHash, createHmac } from 'crypto';

// Color codes for terminal output
const COLORS = {
  reset: '\x1b[0m',
  bright: '\x1b[1m',
  red: '\x1b[31m',
  green: '\x1b[32m',
  yellow: '\x1b[33m',
  blue: '\x1b[34m'
};

class SkipError extends Error {
  constructor(description) {
    super(description);
    this.name = 'SkipError';
  }
}

/**
 * Test result tracking
 */
export class TestRunner {
  constructor(name) {
    this.name = name;
    this.passed = 0;
    this.failed = 0;
    this.skipped = 0;
    this.startTime = Date.now();
  }

  async describe(description, fn) {
    console.log(`\n${COLORS.bright}${COLORS.blue}▶ ${description}${COLORS.reset}`);
    await fn();
  }

  async it(description, fn) {
    try {
      await fn();
      this.passed++;

      console.log(`  ${COLORS.green}✓${COLORS.reset} ${description}`);
    } catch (error) {
      if (error instanceof SkipError) {
        this.skipped++;

        console.log(`  ${COLORS.yellow}⊘${COLORS.reset} ${description} ${COLORS.yellow}(skipped)${COLORS.reset}`);
      } else {
        this.failed++;

        console.log(`  ${COLORS.red}✗${COLORS.reset} ${description}`);
        console.log(`    ${COLORS.red}${error.message}${COLORS.reset}`);
      }
    }
  }

  skip(description) {
    throw new SkipError(description);
  }

  assert(condition, message) {
    if (!condition) {
      throw new Error(message || 'Assertion failed');
    }
  }

  assertEquals(actual, expected, message) {
    this.assert(actual === expected, message || `Expected ${expected}, got ${actual}`);
  }

  assertTrue(value, message) {
    this.assert(value === true, message || `Expected true, got ${value}`);
  }

  assert2xx(response, message) {
    if (typeof response.status !== 'number' || response.status < 200 || response.status >= 300) {
      throw new Error(message || `Expected 2xx, got HTTP ${response.status}`);
    }
  }

  assertNotNull(value, message) {
    if (value === null || value === undefined) {
      throw new Error(message || 'Expected non-null value');
    }
  }

  assertResponseOk(response, message) {
    if (!response.ok) {
      const statusText = response.statusText || 'Unknown Error';
      throw new Error(message || `HTTP ${response.status}: ${statusText}`);
    }
  }

  printSummary() {
    const duration = Date.now() - this.startTime;
    console.log(`\n${COLORS.bright}═══════════════════════════════════════════════════════════════${COLORS.reset}`);
    console.log(`${COLORS.bright}Test Suite: ${this.name}${COLORS.reset}`);
    console.log(`${COLORS.bright}═══════════════════════════════════════════════════════════════${COLORS.reset}`);
    console.log(`  ${COLORS.green}Passed:  ${this.passed}${COLORS.reset}`);
    console.log(`  ${COLORS.red}Failed:  ${this.failed}${COLORS.reset}`);
    console.log(`  ${COLORS.yellow}Skipped: ${this.skipped}${COLORS.reset}`);
    console.log(`  Duration: ${duration}ms`);
    console.log(`${COLORS.bright}═══════════════════════════════════════════════════════════════${COLORS.reset}\n`);

  }

  exit() {
    process.exit(this.failed > 0 ? 1 : 0);
  }
}

/**
 * Service URLs from environment
 */
export const SERVICES = {
  ticketMasala: process.env.TICKET_MASALA_URL || 'http://localhost:8085',
  gatekeeper: process.env.GATEKEEPER_URL || 'http://localhost:8086',
  mailing: process.env.MAILING_SERVICE_URL || 'http://localhost:8087',
  eventPlanner: process.env.EVENT_PLANNER_URL || 'http://localhost:8088',
  mailhog: process.env.MAILHOG_URL || 'http://localhost:8025',
  testReceiver: process.env.TEST_RECEIVER_URL || 'http://localhost:19999',
  agenticService: process.env.AGENTIC_SERVICE_URL || 'http://localhost:3001',
  odooIntegration: process.env.ODOO_INTEGRATION_URL || 'http://localhost:8089',
  rabbitmq: process.env.RABBITMQ_URL || 'http://localhost:15672',
  showcase: process.env.SHOWCASE_URL || 'http://localhost:8092'
};

/**
 * Credentials for the hardened services.
 *
 * Before AI-03/VULN-50 the shared key *was* the identity: every valid key
 * produced a principal named `system` holding role `System`, so a key holder
 * could read every ticket. The harness presumed that, which is why it could not
 * see the fix — a suite that authenticates the old way keeps passing when the
 * caller is refused exactly as intended (VULN-76).
 *
 * So the suite now speaks the current contract: an API key proves *the caller*,
 * and a delegation token proves *who it is acting for* — the same pair the
 * agentic service presents on a staff member's tool call.
 */
const API_KEY = process.env.AGENTIC_API_KEY || process.env.TICKET_API_KEY || 'masala-test-key';
const DELEGATION_KEY = process.env.AGENTIC_DELEGATION_KEY || '';
const GATEKEEPER_KEY = process.env.GATEKEEPER_API_KEY || 'masala-test-key';

/** The signed-in staff member these tests act as. Stable across a run. */
export const STAFF_SUBJECT = process.env.TEST_STAFF_SUBJECT || 'integration-tests-staff';
export const STAFF_ROLES = 'Admin,Employee';

/**
 * Mint a delegation token the way `AgentDelegationService.CreateToken` does:
 *
 *     v1.<base64url("agent|<subject>|<roles>|<expiry>")>.<base64url(hmac-sha256)>
 *
 * The harness mints rather than asks because ticket-masala has no token-minting
 * endpoint — the token is minted by the *staff session* that starts a chat
 * (`AgentProxyController`), which a header-driven test can't hold. Signing it
 * here with the issuer's key is exactly what the issuer does; it is not a bypass.
 */
export function mintDelegationToken({
  subject = STAFF_SUBJECT,
  roles = STAFF_ROLES,
  lifetimeSeconds = 900
} = {}) {
  if (!DELEGATION_KEY) {
    return null;
  }

  const key = /^[0-9a-fA-F]{64}$/.test(DELEGATION_KEY)
    ? Buffer.from(DELEGATION_KEY, 'hex')
    : createHash('sha256').update(DELEGATION_KEY, 'utf8').digest();

  const payload = `agent|${subject}|${roles}|${Math.floor(Date.now() / 1000) + lifetimeSeconds}`;
  const payloadBytes = Buffer.from(payload, 'utf8');
  const signature = createHmac('sha256', key).update(payloadBytes).digest();
  const b64 = (buf) => buf.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

  return `v1.${b64(payloadBytes)}.${b64(signature)}`;
}

/**
 * HTTP request helper with timeout
 */
export async function fetchWithTimeout(url, options = {}, timeout = 5000) {
  const headers = { ...options.headers };

  // The gatekeeper authenticates with its own key header, unchanged by AI-03.
  if (url.startsWith(SERVICES.gatekeeper)) {
    headers['X-Api-Key'] ??= GATEKEEPER_KEY;
  }

  // ticket-masala's agent API and the agentic service both read
  // `Authorization: Bearer`, and both scope work to the delegated subject.
  if (url.startsWith(SERVICES.ticketMasala) || url.startsWith(SERVICES.agenticService)) {
    headers.Authorization ??= `Bearer ${API_KEY}`;
    const token = mintDelegationToken();
    if (token) {
      headers['X-Agent-Delegation'] ??= token;
    }
  }

  try {
    return await fetch(url, {
      ...options,
      headers,
      signal: AbortSignal.timeout(timeout)
    });
  } catch (error) {
    if (error.name === 'TimeoutError' || error.name === 'AbortError') {
      throw new Error(`Request timeout after ${timeout}ms: ${url}`);
    }
    throw error;
  }
}

/**
 * Generate test data
 */
export function generateTestTicket(overrides = {}) {
  const uuid = randomUUID();
  const now = new Date().toISOString();

  return {
    ticket_id: uuid,
    customer_email: `test-${uuid.slice(0, 8)}@example.com`,
    customer_name: 'Test Customer',
    tenant_id: 'test-tenant',
    description: 'Test ticket created by integration test',
    priority: 'medium',
    created_at: now,
    ...overrides
  };
}

/**
 * Generate email send event
 */
export function generateEmailEvent(overrides = {}) {
  const now = new Date().toISOString();

  return {
    event_type: 'email.send',
    timestamp: now,
    source: 'integration-tests',
    to_email: 'recipient@example.com',
    subject: 'Test Email from Integration Tests',
    body_html: '<p>This is a test email.</p>',
    from_email: 'test@garamatic.io',
    from_name: 'Garamatic Test',
    ...overrides
  };
}

/**
 * Generate invoice create_requested event
 */
export function generateInvoiceCreateRequestedEvent(overrides = {}) {
  const now = new Date().toISOString();

  return {
    event_type: 'invoice.create_requested',
    timestamp: now,
    source: 'integration-tests',
    ticket_id: randomUUID(),
    customer_email: 'billing@example.com',
    customer_name: 'Billing Customer',
    amount: 150.00,
    description: 'Integration test invoice line',
    requested_at: now,
    ...overrides
  };
}

/**
 * Generate invoice overdue event
 */
export function generateInvoiceOverdueEvent(overrides = {}) {
  const now = new Date().toISOString();

  return {
    event_type: 'invoice.overdue',
    timestamp: now,
    source: 'integration-tests',
    invoice_id: randomUUID(),
    odoo_invoice_id: 1234,
    customer_email: 'overdue@example.com',
    amount: 250.00,
    days_overdue: 7,
    ...overrides
  };
}

/**
 * Generate ticket assigned event
 */
export function generateTicketAssignedEvent(overrides = {}) {
  const now = new Date().toISOString();

  return {
    event_type: 'ticket.assigned',
    timestamp: now,
    source: 'integration-tests',
    ticket_id: randomUUID(),
    customer_email: 'user@example.com',
    customer_name: 'Test User',
    assigned_to: 'agent-001',
    assigned_by: 'supervisor-001',
    assigned_at: now,
    ...overrides
  };
}

/**
 * Generate user created event
 */
export function generateUserCreatedEvent(overrides = {}) {
  const now = new Date().toISOString();

  return {
    event_type: 'user.created',
    timestamp: now,
    source: 'integration-tests',
    user_id: randomUUID(),
    email: 'newuser@example.com',
    name: 'New User',
    role: 'customer',
    tenant_id: 'test-tenant',
    created_at: now,
    ...overrides
  };
}

/**
 * Mailhog API helpers
 */
export const MailhogAPI = {
  async getMessages() {
    const response = await fetchWithTimeout(`${SERVICES.mailhog}/api/v2/messages`);
    if (!response.ok) throw new Error('Failed to fetch Mailhog messages');
    return response.json();
  },

  async deleteAllMessages() {
    const response = await fetchWithTimeout(`${SERVICES.mailhog}/api/v1/messages`, { method: 'DELETE' });
    if (!response.ok) throw new Error('Failed to delete Mailhog messages');
  },
};

/**
 * Sleep for N milliseconds
 */
export const sleep = (ms) => new Promise(resolve => setTimeout(resolve, ms));

export { randomUUID };
