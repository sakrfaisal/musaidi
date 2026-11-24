# Design workflow

- Before building or changing UI, read `DESIGN.md` for the user's approved design rules and the boundary between exploration and implementation.

# Local machine constraints

- The user's Mac is an Apple M1 with **8 GB RAM**. Keep CPU and memory use modest.
- Prefer building an IPA and testing on the user's physical iPhone through their chosen Sideloadly workflow.
- Use a simulator only when required for a specific runtime or UI check. **Never run more than one simulator at a time.**
- Inspect booted devices before launching Simulator.app or starting tests, and reuse the same device UUID. Opening Simulator.app can automatically boot another default device; account for this and prevent a second instance.
- Run builds and simulator tests sequentially. Disable parallel simulator testing and avoid concurrent heavyweight validation jobs.
- After the necessary checks, shut down the simulator devices started for this task and close Simulator. Do not leave them running between work sessions.
- If the user reports resource pressure, promptly stop this task's simulator/build/test processes. Do not start further heavy checks merely for additional confidence.
- Do not stop unrelated user applications or change system performance/security settings to compensate for resource pressure.
