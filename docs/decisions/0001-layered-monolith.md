# ADR 0001: dependency-inverted layered monolith

Status: accepted; records the current implemented architecture. Earlier Phase 1 notes describe a historical in-memory checkpoint.

## Context

FleetOps has related asset, maintenance, account and equipment-health workflows maintained together. It needs understandable boundaries without the deployment, network and consistency costs of separate services.

## Decision

Deploy one ASP.NET Core API process with a hosted health worker and one SQL Server database. Domain owns validation/transitions; Application owns orchestration, permission checks and contracts; Infrastructure implements EF/Identity persistence; API handles transport and composes services. Dependencies point from Application to Domain and Infrastructure to Application. API references Infrastructure for composition and Domain for shared business types.

Use narrow IAssetRepository, IMaintenanceStore and IHealthReadingStore contracts rather than a generic persistence framework. DbContext supplies change tracking and SaveChanges transaction coordination; there is no additional custom unit-of-work abstraction. Domain methods decide valid state changes; stores coordinate persistence and original concurrency values. Application repeats authorization so controllers are not the sole security boundary.

## Alternatives and consequences

Direct DbContext use everywhere is simpler initially but spreads SQL/EF concerns through application use cases. A generic repository would hide provider behavior while adding indirection without demonstrated need. Microservices would introduce network failure, distributed authorization, deployment and cross-service consistency problems before independent ownership/scaling requirements exist.

This is a layered monolith with dependency inversion, not strict module isolation or a complete Clean Architecture framework. Modules share a database and deployment. Infrastructure changes can still require integration tests across workflows. Splitting a service later requires evidence of an independent boundary and a delivery/consistency design; assembly names alone do not establish that boundary.

Evidence: Program.cs service registration, the four source project references, application interfaces, FleetOpsDbContext, and SQL/HTTP tests. See the [README architecture](../../README.md#architecture).
