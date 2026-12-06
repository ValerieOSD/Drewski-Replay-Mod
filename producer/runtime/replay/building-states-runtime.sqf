// Build independent per-channel timelines; evaluate by replay time, including seeks.
BRV4_tracks=[];
BRV4_lastTime=-1;
BRV41_events=[]; BRV41_active=createHashMap; BRV41_cursor=0; BRV41_loading=false;
if (fileExists "replay\building-states.sqf") then {
    private _defs=createHashMap;
    private _rows=parseSimpleArray (["building-states.sqf"] call BR116_fnc_readPage);
    {
        if ((_x select 0)=="buildingDef") then {
            _x params ["_tag","_id","_terrain","_model","_pos"];
            private _o=objNull;
            private _best=0.25;
            private _candidates=if (_terrain) then {nearestTerrainObjects [_pos,[],5,false,true]} else {BRV4_objects};
            {if (toLower ((getModelInfo _x) param [1,""])==toLower _model) then {private _d=(getPosWorld _x) vectorDistance _pos; if (_d<=_best) then {_best=_d;_o=_x;};};} forEach _candidates;
            _defs set [_id,[_o,createHashMap]];
        };
    } forEach _rows;
    {
        if ((_x select 0)=="buildingState") then {
            _x params ["_tag","_t","_id","_name","_value"];
            private _def=_defs getOrDefault [_id,[]];
            if (count _def>0) then {
                private _channels=_def select 1;
                private _track=_channels getOrDefault [_name,[]];
                _track pushBack [_t,_value];_channels set [_name,_track];
            };
        };
    } forEach _rows;
    { _y params ["_o","_channels"]; if (!isNull _o) then {{_y sort true; BRV4_tracks pushBack [_o,_x,_y,-100];} forEach _channels;}; } forEach _defs;
    diag_log format ["DREWSKI_BUILDING_STATES|channels=%1",count BRV4_tracks];
};
// A sorted queue activates only channels whose next segment is due.
// Long gaps represent idle time, not a door moving for minutes.
BRV41_fnc_segmentStart={
    params ["_rows","_i","_name"];
    private _t=(_rows select _i) select 0;
    if (_i==0 || {_name=="#damage"}) exitWith {_t};
    private _prev=(_rows select (_i-1)) select 0;
    _prev max (_t-750)
};
{
    private _channel=_forEachIndex;
    _x params ["_o","_name","_rows"];
    {BRV41_events pushBack [[_rows,_forEachIndex,_name] call BRV41_fnc_segmentStart,_channel,_forEachIndex];} forEach _rows;
} forEach BRV4_tracks;
BRV41_events sort true;
BRV43_fnc_buildingDamage={
    params ["_o","_value"];
    private _ruin=_o getVariable ["BRV43_ruin",objNull];
    if (_value<1) exitWith {
        if (!isNull _ruin) then {_ruin hideObject true; _o hideObject (_o getVariable ["BRV43_originalHidden",false]);};
        // Partial damage is retained as data; do not irreversibly damage the original terrain model.
    };
    if (isNull _ruin) then {
        private _cfg=configFile >> "CfgVehicles" >> typeOf _o;
        private _class=getText (_cfg >> "DestructionEffects" >> "Ruin1" >> "type");
        if (!isClass (configFile >> "CfgVehicles" >> _class)) then {
            {private _candidate=getText (_x >> "type"); if (isClass (configFile >> "CfgVehicles" >> _candidate) && {toLower (configName _x) find "ruin">=0}) exitWith {_class=_candidate};} forEach ("true" configClasses (_cfg >> "DestructionEffects"));
        };
        if (isClass (configFile >> "CfgVehicles" >> _class)) then {
            _ruin=createVehicleLocal [_class,[0,0,0],[],0,"CAN_COLLIDE"];
            if (!isNull _ruin) then {
                _ruin enableSimulation false; _ruin allowDamage false;
                _ruin setVectorDirAndUp [vectorDir _o,vectorUp _o]; _ruin setPosWorld getPosWorld _o;
                _o setVariable ["BRV43_ruin",_ruin];
                _o setVariable ["BRV43_originalHidden",isObjectHidden _o];
            };
        };
    };
    if (!isNull _ruin) then {_o hideObject true; _ruin hideObject false} else {
        diag_log format ["DREWSKI_BUILDING_STATES|no reversible ruin=%1",typeOf _o];
    };
};
BRV41_fnc_applyBuilding={
    params ["_channel","_i","_time"];
    private _track=BRV4_tracks select _channel;
    _track params ["_o","_name","_rows","_last"];
    if (isNull _o) exitWith {false};
    (_rows select _i) params ["_end","_value"];
    private _moving=_i>0 && {_name!="#damage"} && {_time<_end};
    if (_moving) then {
        private _start=[_rows,_i,_name] call BRV41_fnc_segmentStart;
        private _from=(_rows select (_i-1)) select 1;
        private _f=((_time-_start)/((_end-_start) max 1)) max 0 min 1;
        _value=_from+(_value-_from)*_f;
    };
    if (abs (_value-_last)>0.0001 || {!_moving && {_value!=_last}}) then {
        if (_name=="#damage") then {[_o,_value] call BRV43_fnc_buildingDamage} else {_o animate [_name,_value,true]};
        _track set [3,_value];
    };
    _moving
};
BRV4_fnc_buildingFrame={
    private _time=BRP_time;
    private _loading=BRP_loading && {!BRP_streaming};
    private _reset=BRV4_lastTime<0 || {_time<BRV4_lastTime} || {_time-BRV4_lastTime>1000} || {_loading && {!BRV41_loading}};
    BRV41_loading=_loading;
    if (!_reset && {_time==BRV4_lastTime}) exitWith {};
    BRV4_lastTime=_time;
    if (_reset) then {
        BRV41_active=createHashMap;
        {
            private _channel=_forEachIndex;
            _x params ["_o","_name","_rows"];
            private _i=([_rows,_time] call BR116_fnc_lastRow) max 0;
            if (_i+1<count _rows && {([_rows,_i+1,_name] call BRV41_fnc_segmentStart)<=_time}) then {_i=_i+1};
            if ([_channel,_i,_time] call BRV41_fnc_applyBuilding) then {BRV41_active set [_channel,_i]};
        } forEach BRV4_tracks;
        BRV41_cursor=([BRV41_events,_time] call BR116_fnc_lastRow)+1;
    } else {
        while {BRV41_cursor<count BRV41_events && {(BRV41_events select BRV41_cursor select 0)<=_time}} do {
            (BRV41_events select BRV41_cursor) params ["_start","_channel","_i"];
            BRV41_active set [_channel,_i];
            BRV41_cursor=BRV41_cursor+1;
        };
        {
            private _channel=_x;
            if !([_channel,BRV41_active get _channel,_time] call BRV41_fnc_applyBuilding) then {BRV41_active deleteAt _channel};
        } forEach keys BRV41_active;
    };
};
