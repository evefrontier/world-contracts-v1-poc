## Motivation

The current design has three main problems:

1. Production contract upgrades are painful because assembly behavior is encoded in predefined object shapes.
2. Assemblies are not modular enough for the new game design. Removing or changing a module on an existing assembly can require object migration in Sui.
3. Programmability is restrictive and not generalized across actions.

## Game Design Goals

- Create a base structure.
- Attach modules that provide different functionality.
- Make those functions programmable through rules.

Example :

A player owns a structure and attaches a `Transport` module to make it jump-capable, attach a storage module to enable deposit/withdraw.

The current system cannot fully support this because structures and their behavior are predefined. The design needs to move toward modular structures with programmable actions.

## How We Achieve That

- Define small modules that expose module-specific programmable functions.
- Make those module functions available to a structure when the module is attached.
- Represent action rules as requirements that must be satisfied before the action completes.

## Request Requirement Design Pattern

Every user-facing in-game action creates a `Request`. The `Request` carries a list of `Requirement`s. Each requirement must be satisfied before the action can complete.

Examples:

- `jump` or `deposit` creates a `Request`.
- `inProximity` or `jumpPermitNeeded` is a `Requirement` for that request.

Open question: do modules need to be attached on-chain? If yes, the main reason is to make the structure's available actions and rules visible, composable, and enforceable by the contracts.

## Proposed Architecture

- **Hardware**: the base `Structure`. It owns base lifecycle actions such as `anchor`, `attach_module`, and `detach_module`.
- **Firmware**: modules attached to a `Structure`, such as `Transport` or `Storage`. Firmware exposes module-specific actions such as `jump`, `deposit`, and `withdraw`.
- **Software**: third-party extensions, services, or rules that satisfy requirements.

Firmware actions are programmable. They can have default requirements, which represent digital physics, and custom requirements, which are configured by the owner.

```mermaid
flowchart TD
    Structure["Hardware<br/>Structure"]
    Transport["Firmware <br/>Transport"]
    Storage["Firmware <br/>Storage"]
    Jump["Action<br/>jump"]
    Deposit["Action<br/>deposit / withdraw"]
    JumpReq["Request<br/>transport:jump"]
    StorageReq["Request<br/>storage action"]
    DefaultReq["Default requirements<br/>admin-controlled"]
    CustomReq["Custom requirements<br/>owner-controlled"]
    Services["services<br/>prove and satisfy requirements"]

    Structure -->|attach module| Transport
    Structure -->|attach module| Storage
    Transport -->|exposes| Jump
    Storage -->|exposes| Deposit
    Jump -->|creates| JumpReq
    Deposit -->|creates| StorageReq
    JumpReq --> DefaultReq
    JumpReq --> CustomReq
    StorageReq --> DefaultReq
    StorageReq --> CustomReq
    Services -->|complete_requirement<T>| DefaultReq
    Services -->|complete_requirement<T>| CustomReq
```

## Request Requirement Summary

- `Request` has no abilities, so it behaves like a hot potato. Once created in a transaction, it must be discharged by calling `complete()`.
- `complete()` asserts that the request has no remaining requirements.
- Each `Requirement` is a `(TypeName, bytes)` pair. The type identifies the rule, and the bytes carry per-instance payload such as a target structure ID.
- A rule is satisfied by removing the matching requirement from the request with `complete_requirement<T>`.
- Actions are programmable because they can combine default requirements and owner-defined custom requirements.

## Requirements Table

Requirements can be stored at the hardware level, firmware level, or global level.

- Global requirements are useful for rules that apply to all structures. This avoids duplicating the same rule storage in every structure object.
- Per-structure requirements allow structure-specific behavior.
- `default_requirements` represent digital physics and can only be added or removed by an admin.
- `custom_requirements` are owner-defined rules.

## High Level Flow

```mermaid
sequenceDiagram
    participant Backend
    participant Contract
    participant Service

    Backend->>Contract: Create Request for action
    Contract-->>Backend: Return required Requirements
    loop For each Requirement
        Backend->>Service: Satisfy Requirement
        Service->>Contract: complete_requirement<T>
    end
    Backend->>Contract: complete(Request)
```

### User Story: Anchor a Structure

A player anchors a structure, and the action is verified by an admin-controlled requirement.

1. The backend creates a request for the `anchor` action.
2. The contract checks whether the action has requirements.
3. If requirements exist, the backend calls the relevant service to satisfy each requirement.
4. The backend completes the request once all requirements are satisfied.

### User Story: Jump with a Transport Module

Setup:

- Admin adds the default `inProximity` rule to the `jump` action.
- Owner attaches the `Transport` module to the structure.
- Owner adds a custom `jumpPermitNeeded` rule to the `jump` action.

Flow:

1. The backend builds a request for the `jump` action.
2. The request includes the default `inProximity` requirement and the custom `jumpPermitNeeded` requirement.
3. The backend calls the `inProximity` service to satisfy the default requirement.
4. The backend calls the `jumpPermitNeeded` service to satisfy the custom requirement.
5. The backend completes the request once both requirements are satisfied.

```mermaid
sequenceDiagram
    participant PTB as PTB / Backend
    participant Transport as transport module
    participant Request as Request hot potato
    participant Proximity as is_proximity service
    participant Permit as jump_permit service

    PTB->>Transport: jump(structure)
    Transport-->>PTB: Request { IsProximity, NeedJumpPermit }
    PTB->>Proximity: verify_proximity(&mut request)
    Proximity->>Request: complete_requirement<IsProximity>
    PTB->>Permit: verify_need_jump_permit(&mut request, permit)
    Permit->>Request: complete_requirement<NeedJumpPermit>
    PTB->>Request: complete(request)
```

## End to End Flow

At a high level, every programmable action follows the same contract shape:

1. Create a request for an action.
2. Read the requirements attached to that action.
3. Satisfy each requirement through the correct rule or service.
4. Complete the request.

This keeps the action logic small while allowing requirements to change over time.

Example:

```move
// Hardware creates a request with structure-level requirements.
public fun anchor(cfg: &StructureConfig, ctx: &mut TxContext): (Structure, Request) {
    let s = Structure { /* fields omitted */ };
    let req = request::new(
        b"structure:anchor".to_string(),
        option::some(object::id(&s)),
        default_requirement<Anchor>(cfg),
    );
    (s, req)
}

// Firmware adds module-level requirements for an action.
public fun jump(structure: &Structure, _ctx: &mut TxContext): Request {
    let transport = structure.module_state<Transport>(internal::permit<Transport>());
    let mut requires = requirements<Jump>(&transport.default_requirements);
    requires.append(requirements<Jump>(&transport.custom_requirements));

    request::new(b"transport:jump".to_string(), option::some(object::id(structure)), requires)
}

// A service satisfies one requirement.
public fun verify_need_jump_permit(req: &mut Request, jump_permit: &JumpPermit, ctx: &TxContext) {
    assert!(req.structure_id() == option::some(jump_permit.structure_id), EPermitWrongStructure);
    req.complete_requirement<NeedJumpPermit>(internal::permit());
}
```

## How This Solves the Initial Problems

1. **Contract upgrades become easier** because new rules can be added as requirements instead of changing the base structure shape.
2. **Assemblies become more modular** because functionality lives in attachable firmware modules instead of predefined assembly objects.
3. **Programmability becomes generalized** because all actions use the same request and requirement flow.

## Alternatives Considered

- Keep predefined assemblies and add more action-specific logic. This keeps the current model but does not solve modularity or migration pain.
- Store all requirements directly on each structure. This is simple, but duplicates shared rules and makes global rule updates harder.
- Store all requirements globally. This reduces duplication, but makes per-structure customization harder.

The proposed approach keeps the base structure small, puts module-specific behavior in firmware, and supports both shared and custom requirements.

## Trade-offs in the Current Architecture

The current `world-contracts/` architecture is straightforward and proven, but it makes modularity expensive.

What works well today:

- Each assembly has a clear API. For example, `gate.move` owns gate behavior and `storage_unit.move` owns storage behavior.
- The typed witness extension pattern is simple to reason about.
- Core actions are explicit, which makes the current contracts easier to audit.

Current trade-offs:

- Each assembly encodes its own object shape. Once published, changing fields or removing behavior can require migration.
- Each programmable assembly has a single `extension: Option<TypeName>` slot, so layering multiple independent rules is difficult.
- Rules are action-specific instead of generalized. For example, gate jump permits and storage access checks are implemented in their own modules and APIs.
- Shared lifecycle behavior, such as status, metadata, energy source, owner cap checks, and extension authorization, is repeated across assembly modules.
- Adding a new rule often means editing core assembly code instead of attaching a new requirement.

The request-requirement model keeps the current strengths, but moves programmable behavior out of predefined assemblies and into composable requirements.

## What Becomes Easier and What Becomes Harder

### Easier

- **Adding new rules**: new requirements can be added to an action without changing the base action implementation.
- **Combining rules**: an action can require multiple independent checks, such as proximity, ownership, permits, fuel, or cooldowns.
- **Reusing services**: the same requirement service can be reused across different actions and modules.
- **Changing game design**: default rules and owner-defined rules can evolve without changing the structure object shape.
- **Supporting new modules**: new firmware modules can expose new actions without creating a new predefined assembly type.

### Harder

- **Transaction construction**: the PTB or backend must know which services satisfy which requirements and call them in the same transaction.

// todo: add other points

The main trade-off is moving complexity out of fixed assembly modules and into request construction, requirement storage, and service discovery.