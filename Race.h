#pragma once
#include <stdint.h>

enum { MAX_CARS=24, PACKETS=17 }; // The 2026 season pack grid and packet range.

// One slot per car. Compound and age stay visible when online rivals restrict telemetry.
typedef struct {
    int position, lap, pit, stops, active, gap, lastMS, compound, age;
    int penalties; // Unserved drive-through and stop-go penalties.
    float distance; // Metres covered since the start of the session.
} Car;
typedef struct { int compound, available, fitted, life; } TyreSet; // life is rated laps left.
typedef struct { int wear, usable, deltaMS; } SetPace; // usable is the compound's rated laps. deltaMS is against the fitted set.
enum { TYRE_SETS=20 };
// Forecast for this session: minutes from now, the game's 0 to 5 weather code, percent chance of rain.
typedef struct { int minutes, weather, chance; } Forecast;
enum { FORECASTS=12, LIGHT_RAIN=3, HEAVY_RAIN, STORM };
// Where another car is, seen from the driver's seat. Metres, and metres a second.
typedef struct {
    float along, across; // Centre to centre. Positive is ahead, and to the right.
    float closing; // How fast `along` changes.
    int usable; // A car pointing the same way on the same piece of track.
} Near;

typedef struct { uint32_t lapMS, sectorMS[3]; } LapRecord;

typedef struct {
    uint64_t uid, retired;
    uint32_t frame[PACKETS];
    double seen[PACKETS], busyUntil;
    int lap, pos, pit, gap, behind, speed, total, ideal, latest, rejoin;
    int aheadCar, behindCar; // One-based car slots for comparable gaps. Zero means unknown.
    int race, paused, caution, rain, active, blocked, stops, wheel, wear;
    int player, called, penalty, tyres[4], temp[4], leftWing, rightWing;
    int compound, age, drs, allowed, mode, returning, red, formula;
    float energy, fuel, wearExact[4];
    float fuelTank; // Kilograms, zero if unknown.
    int resultStatus, invalidLap;
    int rivalCar, rivalLap, rivalLastMS, rivalStops, rivalInvalid;
    int warnings; // Track limits and other warnings this session.
    int toLeader; // Milliseconds behind the race leader, zero if leading or unknown.
    int pitLossMS, trafficAheadMS, trafficBehindMS, trafficPosition;
    int intervals[MAX_CARS+1]; // Indexed by position, zero where timing is unusable.
    uint32_t lastMS, bestMS;
    int trackLength, trackId; // Metres and the game's circuit number, -1 if unknown.
    float lapDistance;
    Car field[MAX_CARS];
    TyreSet sets[TYRE_SETS]; // The player's own allocation.
    int weather, forecasts; // rain above is weather at LIGHT_RAIN or worse.
    Forecast forecast[FORECASTS];
    Near near[MAX_CARS]; // From the motion packet, which arrives many times a second.
    float rolling; // The player's own speed forwards, zero in a spin.
    SetPace paces[TYRE_SETS]; // Same order as sets.
    // The game's own pit window. ideal, latest and rejoin hold the window in use.
    int gameIdeal, gameLatest, gameRejoin, gameBlocked;
    int sprint; // An earlier race of the weekend, with no compulsory stop.
    int ownWorn; // Our plan ends with heavily worn tires, so a cheap stop is still welcome.
    int ownPlan, ownStops, ownCompound; // Our race plan is in use, its stops left, and the tires for the next.
    int format; // UDP format of this session, 2025 or 2026.
    // Time trial coaching. Wheel order is rear left, rear right, front left, front right.
    int timeTrial, sector; // Sector is 0, 1 or 2.
    uint32_t currentMS;
    float throttle, brake, steer, slip[4], slipAngle[4], worldX, worldZ; // Steering right is positive.
    LapRecord best, personal, rival; // Packet 14. Zero time means none set.
    // Car Telemetry 2, format 2026 only. Valid while packet 16 is fresh.
    int rules26, aeroStraight, aeroAllowed, overtakeActive, overtakeAllowed, overtakeIn;
} Race;

enum { ACCEPT=1, LAP_CALL, CANCEL_CALL, FULL_SC, VIRTUAL_SC, RETURN_SC,
       END_VSC, RED_FLAG, WING, TIME_PENALTY };
enum { REQUEST_GAPS=20, REQUEST_TYRES, REQUEST_PLAN, REQUEST_ERS,
       REQUEST_PACE, REQUEST_DAMAGE, REQUEST_STATUS, REQUEST_OVERTAKE };
void setPitLoss(Race *r,int lossMS);
// Replaces the game's pit window with ours. No stops left clears it, and stops -1 hands it back.
void setRacePlan(Race *r,int stops,int ideal,int latest,int compound);
int feed(Race *r,const uint8_t *p,int n,double now);
Car carAt(const Race *r,int slot); // Zero-based slot. Out of range returns an empty car.
TyreSet tyreSetAt(const Race *r,int index);
Forecast forecastAt(const Race *r,int index);
Near nearAt(const Race *r,int slot); // Same slots as carAt.
SetPace setPaceAt(const Race *r,int index);
int modernF1(const Race *r); // Cars whose battery reads against a 4 MJ store.
// Buttons held right now. Read apart from the race, so a press can never disturb it.
typedef struct { uint64_t uid; uint32_t frame, held; } ButtonState;
int buttonState(const uint8_t *p,int n,ButtonState *out);
int rainPacket(int tick,int kind,uint8_t *out,int cap);
int fresh(const Race *r,int id,double now);
int radioClear(const Race *r,double now);
int lapRadioKind(const Race *r,double now,int quiet);
int windowOK(const Race *r,double now);
int radioLine(const Race *r, int kind, double now, char *out, int cap);
int demoPacket(int tick,int kind,uint8_t *out,int cap);
int strategyPacket(int tick,int kind,uint8_t *out,int cap);

// Shared, bounded coalescing for alerts arriving together after contact.
typedef struct {
    double holdUntil, wingUntil, penaltyUntil;
    uint64_t session;
    int player, left, right, seconds;
} AlertQueue;
int nextAlert(AlertQueue *q,const Race *r,int event,double now);
