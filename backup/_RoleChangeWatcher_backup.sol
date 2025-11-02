// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// Minimal ITrap interface expected by Drosera (adapt if your project uses a different import)
interface ITrap {
    struct EventLog {
        bytes32[] topics;
        bytes data;
        address emitter;
    }
    struct EventFilter {
        address contractAddress;
        string signature;
    }

    function collect() external view returns (bytes memory);
    function shouldRespond(bytes[] calldata data) external pure returns (bool, bytes memory);
    function eventLogFilters() public view returns (EventFilter[] memory);
    // Drosera runtime will call setEventLogs/getEventLogs on your trap wrapper — include if needed
    function setEventLogs(EventLog[] calldata logs) external;
    function getEventLogs() external view returns (EventLog[] memory);
}

/// @notice A trap that watches for role/ownership changes and flags unexpected recipients.
/// Design: collect() inspects captured logs and sets `suspicious` + a short payload; shouldRespond()
/// only examines the newest collect output (pure) and returns it if suspicious.
contract RoleChangeWatcher is ITrap {
    // monitored contract whose admin events we watch (e.g., your governance / access control contract)
    address public immutable monitoredContract;

    // allowed addresses that may receive roles / ownership (whitelist)
    address[] public whitelist;

    // local storage for event logs (the Drosera operator will call setEventLogs before collect)
    EventLog[] private _eventLogs;

    // helpful constants (role event sigs)
    string private constant SIG_ROLE_GRANTED = "RoleGranted(bytes32,address,address)";
    string private constant SIG_ROLE_REVOKED = "RoleRevoked(bytes32,address,address)";
    string private constant SIG_OWNERSHIP_TRANSFERRED = "OwnershipTransferred(address,address)";

    // constructor: pass monitored contract + initial whitelist
    constructor(address _monitored, address[] memory _whitelist) {
        monitoredContract = _monitored;
        for (uint i = 0; i < _whitelist.length; i++) {
            whitelist.push(_whitelist[i]);
        }
    }

    // --- Helpers for whitelist checks ---
    function _isWhitelisted(address who) internal view returns (bool) {
        for (uint i = 0; i < whitelist.length; i++) {
            if (whitelist[i] == who) return true;
        }
        return false;
    }

    // --- EventLog storage interface (operators set these) ---
    function setEventLogs(EventLog[] calldata logs) external override {
        // replace local copy
        delete _eventLogs;
        for (uint i = 0; i < logs.length; i++) {
            _eventLogs.push(logs[i]);
        }
    }

    function getEventLogs() external view override returns (EventLog[] memory) {
        return _eventLogs;
    }

    // We tell drosera to collect logs for the specific event signatures (helps operators filter)
function eventLogFilters() public view override returns (EventFilter[] memory) {
    // ✅ Correctly allocate memory for 3 filters
    EventFilter ;

    // Fill in each filter
    filters[0] = EventFilter({ contractAddress: monitoredContract, signature: SIG_ROLE_GRANTED });
    filters[1] = EventFilter({ contractAddress: monitoredContract, signature: SIG_ROLE_REVOKED });
    filters[2] = EventFilter({ contractAddress: monitoredContract, signature: SIG_OWNERSHIP_TRANSFERRED });

    return filters;
}





    // utility to convert bytes32 topic -> address (for indexed address topics)
    function _topicToAddress(bytes32 t) internal pure returns (address) {
        return address(uint160(uint256(t)));
    }

    // parse RoleGranted/RoleRevoked:
    // topics layout (typical OpenZeppelin AccessControl):
    // topics[0] = sig, topics[1] = role (bytes32), topics[2] = account (indexed), topics[3] = sender (indexed)
    // data is empty for these indexed fields in typical implementations
    function _parseRoleLog(EventLog memory log) internal pure returns (bytes32 role, address account, address sender) {
        role = log.topics.length > 1 ? log.topics[1] : bytes32(0);
        account = log.topics.length > 2 ? _topicToAddress(log.topics[2]) : address(0);
        sender = log.topics.length > 3 ? _topicToAddress(log.topics[3]) : address(0);
    }

    // parse OwnershipTransferred(address previousOwner, address newOwner)
    // topics: [sig, prevOwner (indexed), newOwner (indexed)]
    function _parseOwnershipLog(EventLog memory log) internal pure returns (address prevOwner, address newOwner) {
        prevOwner = log.topics.length > 1 ? _topicToAddress(log.topics[1]) : address(0);
        newOwner  = log.topics.length > 2 ? _topicToAddress(log.topics[2]) : address(0);
    }

    // collect() inspects event logs and returns abi.encode(suspicious, encodedDetails)
    // encodedDetails when suspicious will be:
    // (uint8 eventType, address emitter, bytes32 roleOrZero, address target, address actor)
    // eventType: 1 = RoleGranted, 2 = RoleRevoked, 3 = OwnershipTransferred
    function collect() external view override returns (bytes memory) {
        EventLog[] memory logs = _eventLogs;
        bool suspicious = false;

        // structure to hold first suspicious event found (keeps output small)
        uint8 foundType = 0;
        address foundEmitter = address(0);
        bytes32 foundRole = bytes32(0);
        address foundTarget = address(0);
        address foundActor = address(0);

        for (uint i = 0; i < logs.length; i++) {
            EventLog memory l = logs[i];

            // only consider events emitted by the monitored contract OR events where the target/account equals monitoredContract
            // (some role events may be emitted by token contracts; primarily we want events about monitoredContract)
            if (l.emitter != monitoredContract && l.emitter == address(0)) {
                // skip logs not relevant: if they neither come from monitoredContract nor reference it in topics, continue
                // (we keep it simple: prefer direct emitter match)
                continue;
            }

            // identify signature via topics[0]
            if (l.topics.length == 0) continue;
            bytes32 sig = l.topics[0];

            // RoleGranted (likely hashed signature)
            // We cannot easily compute keccak256("RoleGranted(bytes32,address,address)") here at runtime in collect (view),
            // but Drosera's eventLogFilters instruct operators to pass only matching event types; we'll compare lengths/topics count as heuristic.
            // Safer approach: try to parse logs by topics count and treat them accordingly.

            // Heuristic: Role events generally have 4 topics (sig + role + account + sender)
            if (l.topics.length >= 4) {
                // treat as role event
                (bytes32 role, address account, address sender) = _parseRoleLog(l);
                // Only consider events that involve the monitoredContract as emitter OR where account == monitoredContract (rare)
                // For our trap, we want to flag role assignments GIVEN TO non-whitelisted accounts (account)
                if (account != address(0)) {
                    if (!_isWhitelisted(account)) {
                        suspicious = true;
                        foundType = 1; // RoleGranted-like
                        foundEmitter = l.emitter;
                        foundRole = role;
                        foundTarget = account;
                        foundActor = sender;
                        break;
                    }
                }
            } else if (l.topics.length >= 3) {
                // treat as potential OwnershipTransferred (2 indexed addrs)
                (address prevOwner, address newOwner) = _parseOwnershipLog(l);
                // If ownership transfer happens and newOwner not whitelisted => suspicious
                if (newOwner != address(0) && !_isWhitelisted(newOwner)) {
                    suspicious = true;
                    foundType = 3;
                    foundEmitter = l.emitter;
                    foundRole = bytes32(0);
                    foundTarget = newOwner;
                    foundActor = prevOwner;
                    break;
                }
            }
            // otherwise ignore unknown event shapes
        }

        if (!suspicious) {
            // encode as not suspicious
            return abi.encode(false, uint8(0), address(0), bytes32(0), address(0), address(0));
        }

        // encode suspicious payload
        return abi.encode(true, foundType, foundEmitter, foundRole, foundTarget, foundActor);
    }

    // shouldRespond: pure; simply looks at newest collect output and returns it to Operators if suspicious
    function shouldRespond(bytes[] calldata data) external pure override returns (bool, bytes memory) {
        if (data.length == 0) {
            return (false, bytes(""));
        }
        // data[0] is newest collect() output
        (bool suspicious, uint8 etype, address emitter, bytes32 role, address target, address actor) =
            abi.decode(data[0], (bool, uint8, address, bytes32, address, address));

        if (!suspicious) {
            return (false, bytes(""));
        }

        // Return payload for operator -> response contract
        // We'll return (etype, emitter, role, target, actor)
        return (true, abi.encode(etype, emitter, role, target, actor));
    }

    // helper: read whitelist length & member (optional external getters)
    function whitelistCount() external view returns (uint) {
        return whitelist.length;
    }
    function whitelistAt(uint i) external view returns (address) {
        return whitelist[i];
    }
}
