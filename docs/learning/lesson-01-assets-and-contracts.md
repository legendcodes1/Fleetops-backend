# Lesson 1: state, contracts and failure-safe edits

Goal: explain and recreate one real business operation before adding framework detail. This lesson is ready for your first attempt; no answer or review is claimed yet.

## Predict before opening the source

An administrator updates an asset with `name = "Changed"` and `serialNumber = " "` using the current ETag. Predict the HTTP outcome and whether the stored/original name changes. Explain what should happen if a second authorized writer edits the same version concurrently. Keep input validation, domain behavior and SQL concurrency separate in your answer.

## Read and trace the actual code

Open these in order:

1. [AssetsController.UpdateAsset](../../src/FleetOps.Api/Controllers/AssetsController.cs): administrator policy, EntityTags.Read, service call, 204 versus 404.
2. [AssetService.UpdateAsync](../../src/FleetOps.Application/Services/AssetService.cs): application access/version validation, delegation to the repository contract.
3. [EfAssetRepository.UpdateDetailsAsync](../../src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs): tracked load, current version check, original version assignment, domain edit, SaveChanges/conflict translation.
4. [Asset.UpdateDetails](../../src/FleetOps.Domain/Entities/Assets.cs): retirement rule, validate both proposed fields before changing either property.
5. [ApiExceptionHandler](../../src/FleetOps.Api/Errors/ApiExceptionHandler.cs): expected exception categories to ProblemDetails. ApiController can reject invalid request fields before this deeper path runs.

The domain method's essential ordering is:

```csharp
var validName = Guard.Text(name, NameMaxLength, nameof(name));
var validSerial = Guard.Text(serialNumber, SerialNumberMaxLength, nameof(serialNumber));
Name = validName;
SerialNumber = validSerial;
UpdatedAt = DateTimeOffset.UtcNow;
```

The actual method checks retirement first. The local values prevent partial object mutation if the second validation fails. In TypeScript, validating both proposed values before assigning `this.name`/`this.serialNumber` solves the same problem; a TS interface alone would not validate runtime input.

Now explain why those checks still cannot prevent two requests from passing a version comparison before either save. Follow the original RowVersion into SQL; do not answer only "the API checked it."

## Your implementation challenge

Close the source. Write a standalone C# `PracticeAsset` in a scratch project or paste the class in chat. Do not replace the production Asset.

- Constructor accepts name/serial, generates an Id and initializes CreatedAt/UpdatedAt together.
- Name/SerialNumber have public getters and private setters.
- Required trimmed name has max length 200; required trimmed serial has max length 100.
- UpdateDetails validates both proposals before mutating either field; it preserves Id/CreatedAt.
- Add one xUnit test proving invalid serial input leaves both fields and UpdatedAt unchanged. Add a valid-edit test proving normalization and identity preservation. Avoid asserting time must advance by a measurable interval or using sleeps.

You may implement a private text validator rather than reaching into the production internal Guard. No EF, HTTP, interfaces or status enum are needed for this first scratch exercise. Compile/run it if your environment permits; otherwise state that it is unrun. After the first attempt, recreate only UpdateDetails from memory once more before checking the source.

## Reply with this small submission

1. Your predicted HTTP/domain/persistence outcomes in 3–5 sentences.
2. The PracticeAsset class and the two tests (or an explicit note that you need a hint to start).
3. One sentence explaining who connects IAssetRepository to EfAssetRepository.
4. What you ran and one uncertainty.

## How the review will work

I will check constructor invariants, trimming/limits, null handling, validation-before-mutation, ID/time preservation and test meaning. I will point to one concrete counterexample if anything fails, ask for a small revision, and review that revision before expanding the lesson. We will then add a fake persistence contract and later replace the fake with an isolated SQL test, explaining what each test can actually prove.

Common mistakes to investigate: assigning Name before validating SerialNumber; public setters bypassing rules; relying on nullable annotations for validation; tests that assert only an exception but never unchanged state; resetting identity/CreatedAt during edits; using Task.Run or async for purely synchronous validation. Use these as review criteria after your attempt rather than copying a completed solution.
