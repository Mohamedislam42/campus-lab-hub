# AI-assistance declaration

As required by Section 11 of the project brief, the team declares the following use of generative AI.

**Tool used:** Claude (Anthropic), through the Claude desktop application (Claude Code), in December 2026.

**What the AI assisted with**

| Area | Nature of the assistance |
|---|---|
| AWS CLI scripts (`scripts/`) | Drafted the scripts and ran them against our Learner Lab account from a team member's machine, at the team's request; fixed Windows/Git Bash issues found while running them. |
| Deployment and testing | Executed the deployment and the T1–T8 test commands and saved the raw outputs in `evidence/`. |
| Documentation | Drafted the README, architecture diagram, IAM matrix, cost estimate, design-decision records, test results and the report draft. |
| Image comparison | Built the baseline image and recorded the measurements in `evidence/docker-image-comparison.md`. |

**What the team did**

- Chose the topic, users and workflows.
- Application code (`app/`, `Dockerfile`, `compose.yaml`): **team, state here who wrote it and whether AI
  was used**. It was created before the session described above; if an earlier AI chat helped, declare it.
- Provided the AWS lab session and credentials (entered by a team member, never shared with the AI as text).
- Performed the steps that require a person: SSH test from a second network, browser workflow checks,
  and the live demonstration.
- Reviewed every script, document and figure, corrected them, and takes responsibility for their accuracy.

**Verification.** Every claim marked *measured* in our documents is backed by a command output in `evidence/`
that the team re-checked. Prices marked *estimated* must be re-checked in the AWS Pricing Calculator.
Sources cited in `docs/design-decisions.md` were opened and read by the team.

> **Team: edit this file so that it is accurate before submitting.** Add which members reviewed which parts,
> and anything else you used AI for. The final report, the presentation and the oral answers must be your own.
