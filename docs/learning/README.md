# Learn FleetOps by rebuilding small pieces

This workbook assumes you already program, particularly in TypeScript/Node.js, and are learning C#/.NET. It uses the current SQL/Identity/health-worker implementation, not the historical in-memory Phase 1 code. Start with [Lesson 1](lesson-01-assets-and-contracts.md); the full map is a reference, not an assignment to read everything at once.

## The mentoring loop

Use this nine-step loop for **every numbered concept** in the chapters:

1. State the problem it solves in your own words.
2. Open the linked FleetOps source and find the named method/type.
3. Trace the listed code steps: input, decision, mutation/I/O, result/failure. Predict behavior before running.
4. Compare the TypeScript/Node counterpart, including where the comparison stops working.
5. Answer the recall question without consulting the source.
6. Implement the small challenge in a scratch file/project or propose a focused patch with a meaningful test.
7. Close the source and recreate the named portion from memory. Explain the design rather than memorizing spelling.
8. Submit your answer, code, test/result and uncertainty for review. The mentor checks the chapter's review focus, gives one counterexample, asks you to correct it, then reviews the revision. No attempt has been submitted or reviewed yet; completed documents do not mean the learning is complete.
9. Explain the listed mistake/tradeoff, then revisit the concept after a later lesson.

Do not replace working production code merely to practice. Use a scratch project or a small proposed diff and disposable test database. Never attach credentials/tokens or change the development schema/data for an exercise. The mentor should ask for one manageable attempt, use hints before a complete answer, and adapt to your demonstrated understanding.

## Route through the code

| Order | Chapter | Outcome |
| --- | --- | --- |
| 1 | [C#](csharp.md) | Read objects, contracts, records, queries, async results and failure paths. |
| 2 | [ASP.NET Core](aspnet-core.md) | Trace a request through binding, services, authentication and HTTP responses. |
| 3 | [EF Core and SQL](database.md) | Explain query execution, atomic persistence, migrations and concurrent writes. |
| 4 | [Architecture](architecture.md) | Defend boundaries and identify genuine distributed-system requirements. |
| 5 | [Testing and debugging](testing.md) | Prove behavior and diagnose realistic failures from evidence. |

Suggested vertical slices: create/edit an asset; assign/start/complete an order; queue/process/read health alerts. For each, draw the call chain, identify its permission boundary and persistence boundary, and predict failure behavior. Master one slice before expanding.

## Submission and review rubric

Submit: concept/lesson ID, a short explanation, your code/diff, one happy-path and one meaningful failure test, observed results (or state that you could not run them), and one tradeoff you are unsure about. A non-code design exercise should include an execution/failure trace instead of invented test results.

Review separately for behavior, invariant preservation, authorization, persistence/concurrency, cancellation/lifetimes, HTTP contract, and clarity. A working happy path is insufficient if failure leaves partial state. The mentor should point to an exact line or scenario in your attempt, explain its consequence, and request a targeted revision. Do not mark an exercise mastered until you can recreate it and handle a changed scenario without looking.

## Production diagnosis sessions

Use these after the related chapter, without immediately reading the implementation:

1. Two technicians try to assign themselves an open order. Predict permission outcomes first; then change the scenario to two authorized supervisors using the same ETag. Where is the race actually decided?
2. A reading returned 202, then the API restarted and GET stayed 404. List the evidence consistent with that outcome and propose a durable acceptance design.
3. `/health/live` is 200 but `/health/ready` is 503 after rollout. Determine whether schema, SQL connectivity, cancellation budget or worker state failed; do not restart blindly or print a connection password.
4. The UI sends a stale ETag. Explain how to reconcile rather than silently retry an edit with a fresh version.
5. Refresh suddenly fails for every user after container replacement. Investigate keyring persistence/application name and ticket expiry/stamps before changing passwords.

The scenarios are exercises, not incidents claimed to have occurred. Tests and prior connection diagnosis are evidence you can consult after making a hypothesis.

## Primary references

Use official references to check language/framework details; source links in the chapters are the authority for what FleetOps actually does: [C# language guide](https://learn.microsoft.com/en-us/dotnet/csharp/), [async/await](https://learn.microsoft.com/en-us/dotnet/csharp/asynchronous-programming/), [dependency injection](https://learn.microsoft.com/en-us/dotnet/core/extensions/dependency-injection), [DbContext lifetime](https://learn.microsoft.com/en-us/ef/core/dbcontext-configuration/).
