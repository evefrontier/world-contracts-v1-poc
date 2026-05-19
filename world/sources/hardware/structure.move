/// Generic in-game hardware. A `Structure` is a bare hull: an id, a pointer
/// to its `OwnerCap`, and (in later steps) attached firmware modules and
/// requirement vectors.
module world::structure;

use std::string::String;
use sui::dynamic_field as df;
use world::{
    owner_cap,
    request::{Self, Request, RequestBuilder},
    requirement::Requirement,
    system_service
};

// TODO : would be nice to have a global config for all actions as requirements
// so its easy to add requirements without upgrading contract

const VERSION: u64 = 1;

public struct Structure has key {
    id: UID,
    owner_cap_id: ID,
    // location_hash: Option<vector<u8>>,
}

public struct Action has store {
    name: String,
    system_requirements: vector<Requirement>,
    custom_requirements: vector<Requirement>,
}

public struct Module<T> has store {
    actions: vector<Action>,
    inner: T,
}
public struct ModuleKey<phantom T>() has copy, drop, store;

#[error(code = 0)]
const EActionNotFound: vector<u8> = "Action is not registered for module";

/// Create a structure and owner cap, returning the anchor authorization request.
#[allow(lint(self_transfer))]
public fun create(ctx: &mut TxContext): (Structure, Request) {
    let s_uid = object::new(ctx);
    let s_id = s_uid.to_inner();
    let cap = owner_cap::create(s_id, ctx);
    let s = Structure { id: s_uid, owner_cap_id: object::id(&cap) };

    let req_builder = request::new("structure:anchor")
        .with_structure_id(s.id.to_inner())
        .with_requirement(system_service::requirement())
        .with_version(VERSION);
    let req = req_builder.build(ctx);
    owner_cap::transfer(cap, ctx.sender());
    (s, req)
}

/// Share a newly created structure object.
public fun share(s: Structure) {
    transfer::share_object(s);
}

/// Delete a structure and return the destroy authorization request.
public fun destroy(s: Structure, ctx: &mut TxContext): Request {
    let req_builder = request::new("structure:destroy")
        .with_structure_id(s.id.to_inner())
        .with_requirement(system_service::requirement())
        .with_version(VERSION);
    let req = req_builder.build(ctx);
    let Structure { id, owner_cap_id: _ } = s;

    object::delete(id);
    req
}

/// Attach typed module state to a structure as a dynamic field.
public fun attach_module<T: store>(
    s: &mut Structure,
    inner: T,
    actions: vector<Action>,
    _ctx: &mut TxContext,
): RequestBuilder {
    df::add(
        &mut s.id,
        ModuleKey<T>(),
        Module {
            actions,
            inner,
        },
    );

    request::new("attach").with_version(VERSION).with_structure_id(s.id.to_inner())
}

/// Register an action that can later be invoked for module type `T`.
public fun register_action<T: store>(
    s: &mut Structure,
    action: Action,
    _: internal::Permit<T>,
    _ctx: &mut TxContext,
) {
    let mod = df::borrow_mut<_, Module<T>>(&mut s.id, ModuleKey<T>());
    mod.actions.push_back(action);
}

/// Trigger a registered action and collect its requirements into a request builder.
public fun interact<T: store>(
    s: &mut Structure,
    name: String,
    _: internal::Permit<T>,
    _ctx: &mut TxContext,
): (&mut Module<T>, RequestBuilder) {
    let structure_id = s.id.to_inner();
    let mut request = request::new(name).with_version(VERSION).with_structure_id(structure_id);
    let mod = df::borrow_mut<_, Module<T>>(&mut s.id, ModuleKey<T>());
    let idx = mod.actions.find_index!(|action| &action.name == &name);
    assert!(idx.is_some(), EActionNotFound);
    let action = mod.actions.borrow(idx.destroy_some());

    action.system_requirements.do_ref!(|req| request = request.with_requirement(*req));
    action.custom_requirements.do_ref!(|req| request = request.with_requirement(*req));

    (mod, request)
}

// === Getters ===

public fun id(s: &Structure): ID { object::id(s) }

public fun owner_cap_id(s: &Structure): ID { s.owner_cap_id }

public fun inner<T>(s: &Module<T>): &T { &s.inner }

public fun inner_mut<T>(s: &mut Module<T>): &mut T { &mut s.inner }

/// Construct an action descriptor with system and custom requirements.
public fun action(
    name: String,
    system_requirements: vector<Requirement>,
    custom_requirements: vector<Requirement>,
): Action {
    Action { name, system_requirements, custom_requirements }
}

/// Borrow typed module state without triggering an action.
public fun module_ref<T: store>(s: &Structure, _: internal::Permit<T>): &Module<T> {
    df::borrow(&s.id, ModuleKey<T>())
}

/// Mutably borrow typed module state without triggering an action.
public fun module_mut<T: store>(s: &mut Structure, _: internal::Permit<T>): &mut Module<T> {
    df::borrow_mut(&mut s.id, ModuleKey<T>())
}
