#pragma once
#include <stdint.h>

typedef struct {
    uint64_t uid, retired;
    uint32_t frame[12];
    double seen[12], busyUntil;
    int lap, pos, pit, gap, behind, speed, total, ideal, latest, rejoin;
    int aheadCar, behindCar; // One-based car slots for comparable gaps. Zero means unknown.
    int race, paused, caution, rain, active, blocked, stops, wheel, wear;
    int player, called, penalty, tyres[4], temp[4], leftWing, rightWing;
    int compound, age, drs, allowed, mode, returning, red, formula;
    float energy, fuel, wearExact[4];
    int resultStatus, invalidLap;
    int rivalCar, rivalLap, rivalLastMS, rivalStops, rivalInvalid;
    int pitLossMS, trafficAheadMS, trafficBehindMS, trafficPosition;
    int intervals[23]; // Indexed by position, zero where timing is unusable.
    uint32_t lastMS, bestMS;
} Race;

enum { ACCEPT=1, LAP_CALL, CANCEL_CALL, FULL_SC, VIRTUAL_SC, RETURN_SC,
       END_VSC, RED_FLAG, WING, TIME_PENALTY };
enum { REQUEST_GAPS=20, REQUEST_TYRES, REQUEST_PLAN, REQUEST_ERS,
       REQUEST_PACE, REQUEST_DAMAGE, REQUEST_STATUS };
void setPitLoss(Race *r,int lossMS);
int feed(Race *r,const uint8_t *p,int n,double now);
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
