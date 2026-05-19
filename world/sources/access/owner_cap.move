module world::owner_cap;

public struct OwnerCap has key {
    id: UID,
    structure_id: ID,
}

public fun create(structure_id: ID, ctx: &mut TxContext): OwnerCap {
    OwnerCap { id: object::new(ctx), structure_id }
}

public(package) fun transfer(owner_cap: OwnerCap, address: address) {
    transfer::transfer(owner_cap, address);
}

// transfer ownerCaps to another character

public fun structure_id_of(cap: &OwnerCap): ID { cap.structure_id }
