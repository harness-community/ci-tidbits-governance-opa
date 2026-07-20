# =============================================================================
# CI Governance Policy — Harness Policy as Code (OPA / Rego)
#
# WHAT THIS FILE IS:
# A Rego script that enforces two CI guardrails. Paste this entire file into
# Harness at: Account/Org/Project Settings → Security and Governance → Policies
# → + New Policy → (name: "Tidbit CI Governance OPA") → paste here → Save.
#
# HOW IT WORKS:
# Harness runs this policy against every pipeline YAML at trigger time (On Run),
# BEFORE any step executes. The pipeline YAML is provided as JSON under
# `input.pipeline`. If ANY `deny[msg]` rule produces a message, the run is
# rejected and the deny messages are shown to the user.
#
# MANDATORY ELEMENTS:
# - `package pipeline` — MUST be "pipeline" so Harness routes to data.pipeline.deny
# - `deny[msg] { ... }` — rules that produce a deny message BLOCK the pipeline
# - `input.pipeline` — the full pipeline YAML as JSON (already expanded by Harness)
#
# DEBUGGING:
# Use the "Testing Terminal" in Harness (inside the Policy editor) to paste a
# sample pipeline YAML and see what deny messages fire (or pass).
# =============================================================================
package pipeline

# -----------------------------------------------------------------------------
# Rule 1 — MANDATORY SECURITY SCAN
# Every CI stage must contain at least one step whose identifier or name signals
# it is a security/scan step (contains "scan" or "security"). This enforces a
# "you must scan before you ship" guardrail without needing the STO module.
# -----------------------------------------------------------------------------
deny[msg] {
    stage := input.pipeline.stages[_].stage   # iterate every stage
    stage.type == "CI"                         # only CI stages
    not stage_has_scan_step(stage)             # ...that lack a scan step
    msg := sprintf("CI stage '%s' must contain a security/scan step (identifier or name containing 'scan' or 'security').", [stage.identifier])
}

# Helper: true if the stage has at least one step that "looks like" a scan step
stage_has_scan_step(stage) {
    step := stage.spec.execution.steps[_].step  # iterate each step in the stage
    is_scan_step(step)                           # succeed if any step is a scan step
}

# Helper: a step counts as a scan step if its name or identifier contains "scan" or "security"
# (case-insensitive). This is name-based; no STO module required.
is_scan_step(step) { contains(lower(step.identifier), "scan") }
is_scan_step(step) { contains(lower(step.identifier), "security") }
is_scan_step(step) { contains(lower(step.name), "scan") }
is_scan_step(step) { contains(lower(step.name), "security") }

# -----------------------------------------------------------------------------
# Rule 2 — BLOCK RISKY COMMANDS
# No Run step command may pipe a remotely fetched script straight into a shell
# (e.g. `curl ... | sh` or `wget ... | bash`). This is a classic supply-chain
# attack vector: you execute arbitrary code from a URL with no review.
# -----------------------------------------------------------------------------
deny[msg] {
    stage := input.pipeline.stages[_].stage
    step := stage.spec.execution.steps[_].step
    step.type == "Run"
    cmd := step.spec.command
    risky_pipe_to_shell(cmd)
    msg := sprintf("Run step '%s' contains a risky 'pipe remote script to shell' command (e.g. curl | sh). Blocked by CI governance policy.", [step.identifier])
}

# Helper: matches a download tool piped into sh/bash (optionally via sudo)
# Examples: "curl ... | sh", "wget ... | sudo bash", etc.
# This pattern is flagged because it runs remote code with no review.
risky_pipe_to_shell(cmd) {
    contains(cmd, "curl")
    regex.match(`\|\s*(sudo\s+)?(sh|bash)`, cmd)
}
risky_pipe_to_shell(cmd) {
    contains(cmd, "wget")
    regex.match(`\|\s*(sudo\s+)?(sh|bash)`, cmd)
}
