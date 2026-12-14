# Rejseplanen REST API 2.0 fixtures

Real responses captured 2026-12-14 (~16:40 CET) from `https://www.rejseplanen.dk/api`
(serverVersion 2.57.4.0, dialect 2.57-Rejseplanen) with `format=json`.
The `accessId` was only sent as a request parameter and never appears in these files.
Lists were trimmed to a few representative entries; `TariffResult` was dropped from trips.

| File | Request |
|---|---|
| location_name_station.json | `location.name?input=Nørreport` |
| location_name_address.json | `location.name?input=Vesterbrogade 1` (only `CoordLocation`, type `ADR`) |
| nearbystops.json | `location.nearbystops?originCoordLat=55.683&originCoordLong=12.571&r=1000` |
| departure_board.json | `departureBoard?id=8600626` (København H). Includes one with `Messages`, one `partCancelled` |
| arrival_board.json | `arrivalBoard?id=8600626` |
| trip_with_messages.json | `trip?originId=8600626&destId=8600512` (København H → Odense), leg has `Messages`, `rtDuration` |
| trip_with_walk.json | `trip?originId=8600646&destCoordLat=55.6761&destCoordLong=12.5683`, has `WALK` legs |
| trip_passlist.json | `trip?...&passlist=1`, legs carry `Stops.Stop[]` |
| journey_detail.json | `journeyDetail?id=<JourneyDetailRef.ref>` |
| error_invalid_location.json | HTTP 400 body for an invalid stop id |
