# Submission checklist

Taken from the project brief (Section 7, "Required milestones and deliverables") and the bonus guide (Sections 6
and 9). ✅ = present in this repository. ☐ = the team still has to do it.

## Milestone B — Technical checkpoint (Week 13, presented, not graded separately)

The brief asks the team to **present**:

| Required | Where / status |
|---|---|
| A working **local** multi-container system | ✅ Verified 2026-12-18 on Docker Desktop (Windows): `docker compose up -d --build`, all 4 containers healthy, `https://localhost/` works. ☐ Show it live. |
| Initial Dockerfile and Compose file | ✅ `Dockerfile`, `compose.yaml`, `.dockerignore`, `.env.example` |
| Evidence of EC2/VPC setup | ✅ `evidence/01-network.log`, `evidence/03-ec2.log`, `evidence/checks-*.log` |
| A vertical slice: a request reaches the app and data is created or retrieved | ✅ T1 in `docs/test-results.md` (staff POST 201, then the viewer sees the record). Show it live in the browser. |
| Remaining access restrictions and technical risks | ☐ Prepare 1 slide: IAM role creation is blocked (LabInstanceProfile used instead), keys expire after 4 h, instances stop when the session ends, single AZ, and the Elastic IP needs approval. |

## Milestone C — Final submission (Week 14, graded, 20 marks)

Submit **one** team package or repository link on Canvas. The repository must be accessible to the teaching team.

| Required | Where / status |
|---|---|
| Complete source code and requirements | ✅ `app/`, `mcpserver/`, `requirements.txt` |
| Dockerfile(s), compose.yaml, .dockerignore, .env.example | ✅ |
| README: prerequisites, local startup, AWS deployment, testing, troubleshooting, teardown | ✅ `README.md` |
| AWS architecture diagram (users, EC2, VPC/subnets, SG, IAM, EBS, S3, data flows) | ✅ `docs/architecture.svg` |
| Cloud configuration evidence, scripts, representative logs, backup/restore evidence | ✅ `scripts/`, `evidence/` (restore: `evidence/07-snapshot-restore.log`) |
| Technical report, about 5–10 pages, following the recommended structure | ☐ `docs/report.md` has all 6 sections, but the team must **write it in its own words** and finish the "Lessons learned" paragraph (it starts mid-sentence). Then export it to PDF/Word for the page count. |
| Test-case evidence | ✅ `docs/test-results.md` + `evidence/` |
| Cost analysis | ✅ `docs/cost-estimate.md`. ☐ Re-check the prices in the AWS Pricing Calculator. |
| Source references | ✅ `docs/design-decisions.md` and report Appendix D |
| Individual contribution table | ✅ `docs/contribution-log.md`. ☐ Fill in the three `(assign)` bonus rows. ☐ Each member should commit their own part. |
| **AI-assistance declaration** | ☐ **Missing**: it was deleted from the repo. Add it back (e.g. `docs/ai-declaration.md`) and link it from the README and the report. |
| Repository access for the teaching team | ☐ The GitHub repo is private: add the instructors as collaborators, or follow their instructions. |
| Final demo, 12–15 min, **every member speaks** | ☐ Cover (1) problem and architecture, (2) a live user workflow, (3) AWS deployment and security, (4) Docker and storage, (5) validation, research and limitations. Everyone must be able to explain their part (oral defence, 1 mark). |
| Live environment on demo day | ☐ Start the Learner Lab session about 15 min early; check `https://35-153-86-60.sslip.io/health`. |

## Bonus — AI agent and MCP (optional, 10 marks; only counts if the core project meets its requirements)

| Required | Where / status |
|---|---|
| Source code: AI agent, MCP server, Dockerfile/Compose changes, `.env.example`, no secrets | ✅ `app/agent.py`, `mcpserver/server.py`, `compose.yaml`, `Caddyfile`, `.env.example` |
| Architecture diagram: app, agent, MCP server, EC2, security group, reverse proxy, the 3 clients, where authentication happens | ✅ `docs/bonus-architecture.svg` |
| README: prerequisites, env vars, local run, deploy, MCP URL, tool list (name, description, schema, read/write), token creation, Claude steps, Gemini CLI snippet (instead of Codex), troubleshooting | ✅ README section "Bonus: AI agent and MCP server" |
| **Demo video** with 4 parts: (1) the app's agent completes a multi-step task through MCP, (2) Claude uses the connector, (3) Gemini CLI uses the server (instead of Codex), (4) a request rejected for a missing or invalid token. Tool calls visible, **tokens hidden**. | ☐ **Not recorded yet.** |
| Codex, or an approved alternative client | ✅ Gemini CLI used instead (README client 3); Codex needs a paid ChatGPT plan. ☐ The guide asks for approval of an alternative; it was not requested, so this part may lose marks. |
| Elastic IP approval | ☐ The guide says "Use an Elastic IP only if approved". Ask for approval, or release it (see `docs/cost-estimate.md`). |
| Rotate keys that leaked | ☐ Create a new Gemini key after recording, and store it with the clipboard method. Re-run `ROTATE=yes bash scripts/11-tokens.sh` if a token ever shows on screen. |

### Demo video script (about 5 minutes)

1. Show the URL `https://35-153-86-60.sslip.io/mcp` and the padlock (valid certificate). In a terminal, run
   `curl -i -X POST https://35-153-86-60.sslip.io/mcp -H "Content-Type: application/json" -d "{}"` → **401**.
2. **App agent:** on `/ui/agent`, paste the technician token (the field is hidden), tick *Allow changes*, and use
   the OSC-002 task from the README. Show the discovered tools, the 4 tool calls and the answer. Then open
   OSC-002 on the Search page to show the new log entry under `technician-demo`.
3. **Claude:** a new chat with the connector on (don't open its settings on camera): "Which lab equipment is DUE for
   calibration?" Show the tool calls.
4. **Gemini CLI:** show `~/.gemini/settings.json` (it holds no token, only the variable name), run `gemini.cmd`,
   then `/mcp` to list the tools, and ask "Using campus_lab_hub, which lab equipment is DUE for calibration?"
   Choose *Allow once* so the tool call is visible.
5. Optional: show a viewer token that sees only 3 tools, and `docker logs campus-lab-hub-mcp-1` (audit lines).
