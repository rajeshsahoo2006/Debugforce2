#!/usr/bin/env node
/**
 * Splunk HEC (HTTP Event Collector) Connection Verification Script
 *
 * Usage (keep your key secure - use env vars, never commit to git):
 *   SPLUNK_URL=https://your-splunk-host:8088 SPLUNK_HEC_TOKEN=your-token node scripts/verify-splunk.js
 *
 * Or for Splunk Cloud:
 *   SPLUNK_URL=https://http-inputs-xxx.splunkcloud.com:8088 SPLUNK_HEC_TOKEN=your-token node scripts/verify-splunk.js
 */

const SPLUNK_URL = process.env.SPLUNK_URL?.replace(/\/$/, '');
const SPLUNK_HEC_TOKEN = process.env.SPLUNK_HEC_TOKEN;

if (!SPLUNK_URL || !SPLUNK_HEC_TOKEN) {
  console.error('Missing required env vars: SPLUNK_URL and SPLUNK_HEC_TOKEN');
  console.error('Usage: SPLUNK_URL=https://host:8088 SPLUNK_HEC_TOKEN=xxx node scripts/verify-splunk.js');
  process.exit(1);
}

const hecEndpoint = `${SPLUNK_URL}/services/collector/event`;

async function verify() {
  console.log('Verifying Splunk HEC connection...');
  console.log('Endpoint:', hecEndpoint);

  try {
    const response = await fetch(hecEndpoint, {
      method: 'POST',
      headers: {
        'Authorization': `Splunk ${SPLUNK_HEC_TOKEN}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        event: { message: 'Splunk connection verification test' },
        sourcetype: '_json',
      }),
    });

    const body = await response.json().catch(() => ({}));

    if (response.ok && (body.code === 0 || body.text === 'Success')) {
      console.log('\n✅ Splunk connection verified successfully!');
      console.log('   Response:', body.text || body);
      process.exit(0);
    } else {
      console.error('\n❌ Splunk connection failed');
      console.error('   Status:', response.status, response.statusText);
      console.error('   Response:', JSON.stringify(body, null, 2));
      process.exit(1);
    }
  } catch (err) {
    console.error('\n❌ Connection error:', err.message);
    if (err.cause) console.error('   Cause:', err.cause.message);
    process.exit(1);
  }
}

verify();
