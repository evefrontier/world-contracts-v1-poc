#[test_only]
module world::storage_tests;

use sui::test_scenario as ts;
use world::{admin_acl, item, storage, structure, system_service};

const ADMIN: address = @0xA071;
const PLAYER: address = @0xA11CE;

// Verifies storage firmware can be attached and its request completed.
#[test]
fun attach_storage_module_to_structure() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (mut s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    let attach_req = storage::attach(&mut s, 2, sc.ctx());
    assert!(attach_req.remaining() == 0);
    attach_req.complete();

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Verifies a firmware module action can be triggered and its request completed.
#[test]
fun deposit_and_withdraw_item_from_storage() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (mut s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    storage::attach(&mut s, 3, sc.ctx()).complete();

    
    storage::register_action(&mut s, "storage:deposit", sc.ctx());
    storage::register_action(&mut s, "storage:withdraw", sc.ctx());
    storage::register_action(&mut s, "storage:get_items", sc.ctx());

    storage::deposit(&mut s, item::new(11111, 5, sc.ctx()), sc.ctx()).complete();
    storage::deposit(&mut s, item::new(77777, 7, sc.ctx()), sc.ctx()).complete();
    storage::deposit(&mut s, item::new(77777, 5, sc.ctx()), sc.ctx()).complete();
    storage::deposit(&mut s, item::new(22222, 15, sc.ctx()), sc.ctx()).complete();

    let items = storage::get_items(&s);
    assert!(items.length() == 3);

    let (withdrawn, withdraw_req) = storage::withdraw(&mut s, 77777, 10, sc.ctx());
    assert!(withdraw_req.remaining() == 0);
    withdraw_req.complete();
    assert!(item::type_id(&withdrawn) == 77777);
    assert!(item::quantity(&withdrawn) == 10);
    item::delete(withdrawn);

    let items = storage::get_items(&s);
    assert!(items.length() == 3);
    let idx = items.find_index!(|stored| stored.type_id() == 77777);
    assert!(idx.is_some());
    assert!(item::quantity(items.borrow(idx.destroy_some())) == 2);

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Should beable to add custom requirement to an action by ownerCap 

// Should be able to add system requirement to an action by adminACL 