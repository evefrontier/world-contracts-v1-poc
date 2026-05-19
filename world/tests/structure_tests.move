#[test_only]
module world::structure_tests;

use sui::test_scenario as ts;
use world::{admin_acl, location_service, structure, system_service};

const ADMIN: address = @0xA071;
const PLAYER: address = @0xA11CE;

public struct TestFirmwareModule has store {
    value: u64,
}

// Verifies structure creation emits an anchor request requiring authorization.
#[test]
fun create() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (s, mut req) = structure::create(sc.ctx());

    assert!(req.remaining() == 1);

    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Verifies structure destruction emits and completes its authorization request.
#[test]
fun destroy() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    let mut destroy_req = structure::destroy(s, sc.ctx());
    assert!(destroy_req.remaining() == 1);
    system_service::is_authorized(&mut destroy_req, &acl, sc.ctx());
    destroy_req.complete();

    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Verifies arbitrary typed firmware state can be attached to a structure.
#[test]
fun attach_firmware_module_to_structure() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (mut s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    let attach_req = structure::attach_module(
        &mut s,
        TestFirmwareModule { value: 42 },
        vector[],
        sc.ctx(),
    ).build(sc.ctx());
    assert!(attach_req.remaining() == 0);
    attach_req.complete();

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Verifies an action can be registered after module attachment.
#[test]
fun register_action_to_module() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (mut s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    structure::attach_module(&mut s, TestFirmwareModule { value: 42 }, vector[], sc.ctx())
        .build(sc.ctx())
        .complete();
    structure::register_action<TestFirmwareModule>(
        &mut s,
        structure::action("test:fire", vector[], vector[]),
        internal::permit(),
        sc.ctx(),
    );

    let (_, fire_req_builder) = structure::interact<TestFirmwareModule>(
        &mut s,
        "test:fire",
        internal::permit(),
        sc.ctx(),
    );
    let mut fire_req = fire_req_builder.build(sc.ctx());
    fire_req.complete();

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}

// Verifies interacting with a module action exposes state and requirements.
#[test]
fun interact_for_specific_module_action() {
    let mut sc = ts::begin(ADMIN);
    sc.next_tx(PLAYER);

    let (mut s, mut req) = structure::create(sc.ctx());
    let acl = admin_acl::init_for_testing(sc.ctx());
    system_service::is_authorized(&mut req, &acl, sc.ctx());
    req.complete();

    structure::attach_module(
        &mut s,
        TestFirmwareModule { value: 42 },
        vector[
            structure::action(
                "test:scan",
                vector[],
                vector[location_service::requirement(vector[1, 2, 3])],
            ),
        ],
        sc.ctx(),
    )
        .build(sc.ctx())
        .complete();

    let (firmware_module, scan_req_builder) = structure::interact<TestFirmwareModule>(
        &mut s,
        "test:scan",
        internal::permit(),
        sc.ctx(),
    );
    assert!(structure::inner(firmware_module).value == 42);

    let mut scan_req = scan_req_builder.build(sc.ctx());
    assert!(scan_req.remaining() == 1);
    location_service::verify_proximity(&mut scan_req, sc.ctx());
    scan_req.complete();

    structure::share(s);
    admin_acl::destroy_for_testing(acl);
    sc.end();
}
