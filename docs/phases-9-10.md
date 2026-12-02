# Phases 9–10: portfolio documentation and active mentoring

## Phase 9 delivery

README.md now describes the business problem, verified technology/features, dependency/runtime Mermaid diagrams, a selected-column ERD, endpoint/access map, local setup, testing, decisions, measured reliability/performance, limits and planned improvements. docs/api-usage.md supplies authenticated asset/work-order/reading examples, enum/filter details, ETags and error handling. docs/portfolio.md supplies three evidence-based resume candidates, a demonstration narrative, interview prompts and suggested commit boundaries.

Added ADR 0001 (current layered monolith), 0004 (bounded queue/loss contract), and 0005 (real SQL verification and deliberate deployment boundaries), retaining ADRs 0002/0003. The README labels earlier phase notes as historical and links the latest verification evidence. Existing Phase 6–8 implementation changes were preserved, not reset/staged/committed.

Architectural documentation follows the source rather than inventing stronger guarantees: API composes Infrastructure; health responses currently serialize domain types; audits use logical IDs without polymorphic FKs; queues/limits are process-local; Identity tickets are opaque; no self-claim endpoint, durable broker, frontend, hosted CI success or executed Azure rollout is claimed. Benchmarks include their environment/sample/workload limits, not a universal speedup or fabricated coverage percentage.

Understand the distinction between code, local test/benchmark evidence and hosted operational evidence. A professional README should expose the tradeoffs a reviewer would otherwise discover by reading the implementation.

Phase 9 interview questions:

1. Which current guarantee is enforced at each of the HTTP, application, domain and SQL boundaries?
2. What would you need to measure or deploy before claiming production reliability rather than local correctness?

## Phase 10 delivery

docs/learning contains a mentoring entry point, five concept chapters and an initial asset exercise. Every requested concept is mapped to current code or explicitly to an unimplemented design comparison. Each entry uses the shared nine-step loop: problem → source → code walk → Node/TypeScript comparison → recall → challenge → source-closed recreation → submitted-attempt review → mistakes/tradeoffs.

Files:

- learning/README.md: learning order, review rubric, submission format and realistic failure scenarios.
- learning/csharp.md: objects/classes, interfaces, abstract classes, records, generics, collections, enumeration/querying, LINQ/lambdas, async/tasks, exceptions and nullability.
- learning/aspnet-core.md: DI/lifetimes, controllers/routes/middleware, binding/validation, authentication/authorization, configuration and logging.
- learning/database.md: EF/DbContext, tracking, migrations, query translation, transactions, indexes and concurrency.
- learning/architecture.md: layering/Clean Architecture, SOLID/inversion, repository/unit of work, monolith/service boundaries, REST, events/queues/cache and distributed failures.
- learning/testing.md: unit/integration tests, doubles, Testcontainers, diagnosis and measurement.
- learning/lesson-01-assets-and-contracts.md: first prediction, actual-code trace and a scratch PracticeAsset/two-test challenge.

Interactive mentoring has started with an exercise, not been completed on the learner's behalf. No learner attempt has been submitted, reviewed or marked mastered. The next step is your Lesson 1 response; the mentor should review the actual code/explanation, give a concrete counterexample/hint, request a revision, and adapt the next lesson. Reading a workbook alone does not establish mastery.

Understand validation-before-mutation, where contracts are wired, and why a version precheck needs a SQL conditional update. Use a scratch file/project or proposed diff for practice; do not alter the working backend or development database just to complete a lesson.

Phase 10 interview questions:

1. Why can a record with an array member still expose mutable data, and how does that affect equality/copy assumptions?
2. Why does a singleton BackgroundService create fresh scopes instead of retaining a request's DbContext?

## Verification and scope

This phase changes documentation only. API/database contents, running services, runtime behavior, Git history and cloud resources are not changed. API examples were cross-checked against controllers, contracts, enum definitions, security checks and existing HTTP tests; mutating examples were not executed against the user's database. Documentation setup commands describe intentional operator actions, not actions performed by writing the README.

Verified November 20, 2026:

- Windows solution build passed with zero warnings/errors. The Docker verification build reused unchanged source/test layers; this phase does not change application binaries.
- The complete Docker suite passed again: 60 API, 15 Application, 67 Domain and 23 Infrastructure cases; **165 passed, zero failures/skips**. Reports are in `artifacts/test-results/12bca83a613b46b1b451e4023ce770d8/`.
- Checked all 14 new Markdown files: 96 local links/anchors resolved, code fences balanced, three Mermaid source blocks present, and no trailing whitespace found. Diagram labels/relationships were reviewed against project references and EF mappings; GitHub's actual Mermaid rendering was not exercised.
- Extracted README/API PowerShell snippets and parsed them with the PowerShell parser successfully. They were not executed; setup and example mutations remain explicit operator actions. Extracted syntax-check files are ignored under `artifacts/docs/`.
- `git diff --check` passed; no source reset, staging, commit, push or cloud action was performed.

GitHub rendering/hosted CI and Azure deployment remain separate unperformed checks; the ERD is intentionally a selected-column view rather than a complete Identity schema dump. Resume candidates are suggestions, not claims of employment or production adoption. Phase 10's ongoing learner-specific reviews remain pending actual submissions.
