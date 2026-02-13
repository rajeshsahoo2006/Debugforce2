# Apex Log Monitor

Stream Salesforce Apex debug logs in real-time and analyze them for errors, exceptions, and governor limit issues.

---

## Overview

The Apex Log Monitor is a local web app that:

1. **Streams** `sf apex log tail` output from your Salesforce org in real time
2. **Writes** logs to `.debugforce/logs/apex-tail.log` for analysis in Cursor
3. **Displays** logs in a browser with error/warning highlighting
4. **Works with** Cursor AI + **Salesforce MCP** – reference the log file in chat for analysis; use MCP for org queries, Apex, and deployments

---

## Prerequisites

- **Node.js** (v14+)
- **Salesforce CLI** (`sf`) installed and authenticated
- At least one **connected org** (`sf org list` should show a Connected org)
- A **Debug Level** named `DEBUG` in your org (or update the server to use your level)
- **Salesforce MCP** in Cursor (optional, for org operations during analysis) – see [MCP integration](#salesforce-mcp-integration)

---

## How to Run

### From the project root

```bash
npm run apex-log-monitor
```

### Directly

```bash
node tools/apex-log-monitor/server.js
```

### With options

```bash
# Custom port (default: 3456)
node tools/apex-log-monitor/server.js --port=4000

# Default org when none selected in UI
node tools/apex-log-monitor/server.js --org=my-sandbox

# Both
node tools/apex-log-monitor/server.js --port=4000 --org=my-sandbox
```

### Environment variables

- **PORT** – Server port (overrides default 3456)

---

## How to Use

1. **Open the app**  
   Go to **http://localhost:3456** in your browser.

2. **Select an org** (optional)  
   Use the dropdown to pick a connected org. Leave as **(Use default org)** to use your project’s default org.

3. **Start log tail**  
   Click **Start Log Tail**. The server runs `sf apex tail log --debug-level DEBUG` for the selected org. Logs stream into the left panel and are **written to `.debugforce/logs/apex-tail.log`**.

4. **Trigger activity**  
   Perform actions in Salesforce (run flows, triggers, Apex, etc.) so logs are generated.

5. **Analyze via Cursor + Salesforce MCP**  
   In Cursor chat, reference the log file: **`@.debugforce/logs/apex-tail.log`** and ask the AI to analyze it. The AI can use **Salesforce MCP** (SOQL, Apex run, deploy) for follow-up actions.

6. **Stop**  
   Click **Stop** when finished. The log file retains the captured content for later analysis.

7. **Optional: Local Analyze**  
   Click **Analyze** for a quick local regex scan (summary + error list) in the UI.

8. **Refresh orgs**  
   Click **Refresh** to reload the list of connected orgs.

---

## UI Components

| Component | Description |
|----------|-------------|
| **Org dropdown** | Connected orgs from `sf org list`; "(Use default org)" uses the project default |
| **Start Log Tail** | Starts `sf apex tail log`; logs stream to UI and `.debugforce/logs/apex-tail.log` |
| **Stop** | Stops the log tail process (file is kept) |
| **Analyze** | Quick local regex analysis (summary + error list) |
| **Refresh** | Reloads the org list (cache TTL: 2 minutes) |
| **Real-time Log Output** | Live stream of Apex debug logs |
| **Analysis panel** | Log file path + Cursor/Salesforce MCP instructions; shows local analysis when Analyze is clicked |

---

## What Gets Detected

The analyzer looks for these patterns in the log output:

| Pattern | Type | Severity |
|---------|------|----------|
| `EXCEPTION_THROWN` | Apex exception | error |
| `FATAL_ERROR` | Fatal error | error |
| `UNHANDLED_EXCEPTION` | Unhandled exception | error |
| `VALIDATION_FAIL` | Validation rule failure | error |
| `VALIDATION_FORMULA` | Validation formula | warning |
| `LIMIT_USAGE` | Governor limit usage | warning |
| `System.LimitException` | Limit exceeded | error |
| `System.Exception` | Generic system exception | error |
| `NullPointerException` | Null pointer | error |
| `FATAL_ERROR` / Apex script unhandled | Fatal | error |

---

## Analysis Output

- **No issues:** `✅ No errors, exceptions, or warnings detected in this log.`
- **Issues found:** Summary plus:
  - **Errors** – One line per finding with type and truncated excerpt
  - **Quick fixes** – Short suggestions (validation, Apex, limits)

---

## API Endpoints

The server exposes a simple HTTP API:

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/` | GET | Serves the web UI |
| `/api/orgs` | GET | List connected orgs. `?refresh=1` to bypass cache |
| `/api/start` | POST | Start log tail. Body: `{"org": "alias"}` or `{}` for default |
| `/api/stop` | POST | Stop log tail |
| `/api/logs` | GET | Get current log buffer and `logPath` (e.g. `.debugforce/logs/apex-tail.log`) |
| `/api/analyze` | POST | Analyze logs. Body: `{"logContent": "..."}` or `{}` to use buffer |

---

## How It Works

1. **Server** – Node.js HTTP server (port 3456) serves the UI and REST endpoints.
2. **Log tail** – Starts `sf apex tail log`; each chunk is appended to an in-memory buffer and to `.debugforce/logs/apex-tail.log`.
3. **File writing** – Creates `.debugforce/logs/` if missing; overwrites `apex-tail.log` on each Start, streams append during the session.
4. **Polling** – The UI polls `/api/logs` every 500ms to update the log view and show the saved file path.
5. **Cursor analysis** – Reference `.debugforce/logs/apex-tail.log` in Cursor chat; the AI analyzes it and can use Salesforce MCP for org operations.
6. **Local Analyze** – Optional regex-based scan of the buffer for quick feedback.

---

## Debug Level

The server uses `--debug-level DEBUG`. Ensure a debug level named **DEBUG** exists in your org:

1. Setup → Debug Logs → Debug Levels
2. Create a level with Developer Name `DEBUG` and set Apex Code to `DEBUG` or `FINEST`

Or change the server code (around line 94) to use your own level name.

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| "No logs to analyze" | Start the tail, wait for activity in the org, then Analyze |
| Org dropdown empty | Run `sf org list` to confirm auth; click Refresh |
| "Debug Level not found" | Create a `DEBUG` level in Setup → Debug Logs, or change the server |
| Port in use | Use `--port=YYYY` or set `PORT` env var |
| Log tail doesn't start | Ensure `sf` is authenticated and the project has a default org |

---

## Salesforce MCP Integration

The Apex Log Monitor writes logs to `.debugforce/logs/apex-tail.log`. Use **Cursor chat** with the **Salesforce MCP** for analysis.

### Setup

Ensure **Salesforce MCP** is in your Cursor config (`.cursor/mcp.json`):

```json
{
  "mcpServers": {
    "Salesforce DX": {
      "command": "npx",
      "args": ["-y", "@salesforce/mcp@latest", "--orgs", "YOUR_ORG", "--toolsets", "orgs,metadata,data,users", "--allow-non-ga-tools"]
    }
  }
}
```

### Workflow

1. Run the Apex Log Monitor and **Start Log Tail**.
2. Trigger activity in Salesforce to generate logs.
3. Click **Stop** when done.
4. In Cursor chat, reference the file: **`@.debugforce/logs/apex-tail.log`**
5. Ask: *"Analyze this Apex log for errors and suggest fixes"*
6. The AI analyzes the log; use Salesforce MCP tools (SOQL, `run_apex`, deploy) for follow-up actions (e.g. query records, run test Apex, deploy fixes).

### Log file

- **apex-tail.log** – Written by this monitor; overwritten each time you click Start.
