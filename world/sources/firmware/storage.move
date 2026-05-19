module world::storage;

use std::string::String;
use world::{item::{Self, Item}, request::Request, structure::{Self, Structure}};

const VERSION: u64 = 1;

public struct Storage has store {
    max_capacity: u64,
    items: vector<Item>,
}

#[error(code = 0)]
const EStorageFull: vector<u8> = "Storage is full";
#[error(code = 1)]
const EItemNotFound: vector<u8> = "Item type is not in storage";

// Attach storage firmware module to a structure
public fun attach(s: &mut Structure, max_capacity: u64, ctx: &mut TxContext): Request {
    let storage = Storage { max_capacity, items: vector[] };
    structure::attach_module(s, storage, vector[], ctx).build(ctx)
 
}

// Register storage actions after the storage module has been attached.
public fun register_action(s: &mut Structure, action_name: String, ctx: &mut TxContext) {
    structure::register_action<Storage>(
        s,
        structure::action(action_name, vector[], vector[]),
        internal::permit(),
        ctx,
    );
}

// deposit items to the storage
public fun deposit(s: &mut Structure, item: Item, ctx: &mut TxContext): Request {
    let (storage_module, req_builder) = structure::interact<Storage>(
        s,
        "storage:deposit",
        internal::permit(),
        ctx,
    );
    let storage = structure::inner_mut(storage_module);

    let idx = storage.items.find_index!(|stored| stored.type_id() == item.type_id());
    if (idx.is_some()) {
        item::merge(storage.items.borrow_mut(idx.destroy_some()), item);
    } else {
        assert!(storage.items.length() < storage.max_capacity, EStorageFull);
        storage.items.push_back(item);
    };

    // proximity requiement 

    req_builder.build(ctx)
}

// withdraw items from the storage
public fun withdraw(
    s: &mut Structure,
    type_id: u64,
    quantity: u32,
    ctx: &mut TxContext,
): (Item, Request) {
    let req_builder = {
        let (_, req_builder) = structure::interact<Storage>(
            s,
            "storage:withdraw",
            internal::permit(),
            ctx,
        );
        req_builder
    };
    let mut stored = {
        let storage = structure::inner_mut(structure::module_mut<Storage>(s, internal::permit()));
        let idx = storage.items.find_index!(|item| item.type_id() == type_id);
        assert!(idx.is_some(), EItemNotFound);
        storage.items.swap_remove(idx.destroy_some())
    };
    let item = item::split(&mut stored, quantity, ctx);
    if (stored.quantity() == 0) {
        item::destroy_zero(stored);
    } else {
        let storage = structure::inner_mut(structure::module_mut<Storage>(s, internal::permit()));
        storage.items.push_back(stored);
    };
    (item, req_builder.build(ctx))
}

// get items from the storage
public fun get_items(s: &Structure): &vector<Item> {
    &structure::inner(structure::module_ref<Storage>(s, internal::permit())).items
}
