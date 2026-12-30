#include "Race.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

// EA 2026 Season Pack v1.2 layouts written out field by field, independent of the
// decoder's offsets. The size checks pin them to EA's published packet sizes.
#pragma pack(push,1)
typedef struct {
    uint16_t format; uint8_t year, major, minor, version, id;
    uint64_t uid; float time; uint32_t frame, overall; uint8_t player, second;
} Header;
typedef struct {
    Header h; uint8_t weather; int8_t track, air; uint8_t laps; uint16_t length;
    uint8_t type; int8_t trackId; uint8_t formula; uint16_t left, duration;
    uint8_t pitLimit, paused, spectating, spectated, sli, zones, marshal[21*5];
    uint8_t safety, network, forecasts, forecast[64*8], accuracy, ai;
    uint32_t links[3]; uint8_t ideal, latest, rejoin, settings[11]; uint32_t clock;
    uint8_t more[45]; float sectors[2];
    uint8_t aeroStatus, full, fullZones[8*8], partial, partialZones[8*8], drsZones, drs[4*8];
    float reaction; uint8_t assists[5];
} Session;
typedef struct {
    uint32_t last, current; uint16_t s1; uint8_t m1; uint16_t s2; uint8_t m2;
    uint16_t gap; uint8_t gapMinutes; uint16_t leader; uint8_t leaderMinutes;
    float distance, total, delta;
    uint8_t position, lap, pit, stops, sector, invalid, penalties, warnings, cuts,
        drives, stopgo, grid, driver, result, lane;
    uint16_t inLane, stopped; uint8_t serve; float trap; uint8_t trapLap;
} Lap;
typedef struct { Header h; Lap cars[24]; uint8_t rivals[2]; } Laps;
typedef struct {
    uint16_t speed; float throttle, steer, brake; uint8_t clutch; int8_t gear;
    uint16_t rpm; uint8_t drs, lights; uint16_t lightBits, brakes[4];
    uint8_t surface[4], inner[4], engine; float pressure[4]; uint8_t ground[4];
} Telemetry;
typedef struct { Header h; Telemetry cars[24]; uint8_t panels[2]; int8_t gear; } Telemetries;
typedef struct {
    uint8_t tc, abs, mix, bias, limiter; float fuel, capacity, laps; uint16_t maxRPM, idle;
    uint8_t gears, drsAllowed; uint16_t drsDistance; uint8_t actual, visual, age; int8_t flags;
    float ice, mguk, energy; uint8_t mode; float harvestK, harvestH, limit, deployed; uint8_t netPaused;
} Status;
typedef struct { Header h; Status cars[24]; } Statuses;
typedef struct {
    float wear[4]; uint8_t tyres[4], brakes[4], blisters[4], leftWing, rightWing, rest[16];
} Damage;
typedef struct { Header h; Damage cars[24]; } Damages;
typedef struct {
    uint8_t aero, aeroAllowed; uint16_t aeroIn; uint8_t overtakeAllowed, overtakeActive;
    uint16_t overtakeIn; uint8_t rules, wrongWay;
} Extra;
typedef struct { Header h; Extra cars[24]; } Extras;
typedef struct {
    float at[3], speed[3]; int16_t ahead[3], right[3], force[3]; float yaw, pitch, roll;
} Motion;
typedef struct { Header h; Motion cars[24]; } Motions;
#pragma pack(pop)
_Static_assert(sizeof(Header)==29,"header");
_Static_assert(sizeof(Session)==926,"session");
_Static_assert(sizeof(Laps)==1399,"laps");
_Static_assert(sizeof(Telemetries)==1448,"telemetry");
_Static_assert(sizeof(Statuses)==1445,"status");
_Static_assert(sizeof(Damages)==1133,"damage");
_Static_assert(sizeof(Extras)==269,"telemetry 2");
_Static_assert(sizeof(Motions)==1325,"motion");

static Race r;
static uint32_t tick;
static double now=10;
static int send(void *packet,int id,int size){
    Header *h=packet;
    h->format=2026; h->year=26; h->version=1; h->id=(uint8_t)id;
    h->uid=77; h->overall=++tick; h->player=23; h->second=255;
    return feed(&r,packet,size,now);
}
static void says(int kind,const char *text){
    char line[256];
    radioLine(&r,kind,now,line,sizeof line);
    if(strcmp(line,text)){printf("Expected '%s', got '%s'\n",text,line);assert(0);}
}

int main(void){
    // The last slot of a 24-car grid catches any wrong stride.
    enum { ME=23 };
    static Session s; static Laps l; static Telemetries t; static Statuses st; static Damages d; static Extras x;
    s.laps=20; s.type=15; s.formula=13; s.ideal=5; s.latest=8; s.rejoin=24;
    s.forecasts=1; memcpy(s.forecast,(uint8_t[]){15,10,3,30,0,20,0,65},8);
    assert(send(&s,1,sizeof s)==CANCEL_CALL);
    assert(r.total==20&&r.race&&r.formula==13&&r.ideal==5&&r.latest==8&&r.rejoin==24&&!r.caution);
    assert(r.forecasts==1&&forecastAt(&r,0).minutes==10&&forecastAt(&r,0).weather==LIGHT_RAIN&&forecastAt(&r,0).chance==65);
    for(int i=0;i<24;i++){
        // Slot 23 runs P22. Slots 21 and 22 fill P23 and P24 behind it.
        int pos=i==ME?22:i==21?23:i==22?24:i+1;
        l.cars[i]=(Lap){.position=(uint8_t)pos,.lap=3,.result=2,.gap=(uint16_t)(1000+pos),.last=90000};
    }
    assert(send(&l,2,sizeof l)==ACCEPT);
    assert(r.pos==22&&r.lap==3&&r.gap==1022&&r.lastMS==90000);
    assert(r.behind==1023&&r.behindCar==22&&r.aheadCar==21&&r.rivalCar==21);
    assert(r.intervals[23]==1023&&r.intervals[24]==1024);
    setPitLoss(&r,5000);
    assert(!r.trafficPosition); // Runs off the back of the grid. Never invent a gap.
    l.cars[22].gap=9000; send(&l,2,sizeof l);
    assert(r.trafficPosition==23&&r.trafficAheadMS==3977&&r.trafficBehindMS==5023);
    l.cars[ME].lap=4;
    assert(send(&l,2,sizeof l)==LAP_CALL);

    t.cars[ME].speed=321; t.cars[ME].drs=1;
    for(int i=0;i<4;i++)t.cars[ME].inner[i]=(uint8_t)(90+i);
    assert(send(&t,6,sizeof t)==ACCEPT&&r.speed==321&&r.drs&&r.temp[3]==93&&radioClear(&r,now));
    t.cars[ME].steer=0.5f;
    assert(send(&t,6,sizeof t)==ACCEPT&&!radioClear(&r,now));
    st.cars[ME]=(Status){.fuel=42.5f,.laps=1.5f,.visual=17,.age=4,.energy=2000000,.mode=3};
    assert(send(&st,7,sizeof st)==ACCEPT&&r.fuel==1.5f&&r.fuelTank==42.5f&&r.compound==17&&r.age==4&&r.mode==3);
    says(REQUEST_ERS,"Battery about 50 percent.");
    d.cars[ME]=(Damage){.wear={10,11,12,13}};
    assert(send(&d,10,sizeof d)==ACCEPT&&r.wear==13&&r.wheel==3);
    d.cars[ME].rightWing=20;
    assert(send(&d,10,sizeof d)==WING&&r.rightWing==20);
    st.cars[20].visual=18; st.cars[20].age=11;
    assert(send(&st,7,sizeof st)==ACCEPT&&carAt(&r,20).compound==18&&carAt(&r,20).age==11);
    assert(carAt(&r,22).position==24&&carAt(&r,22).gap==9000);
    static struct __attribute__((packed)) { Header h; uint8_t car, sets[20][10], fitted; } g;
    g.car=ME; g.sets[19][1]=17; g.sets[19][3]=1; g.sets[19][5]=16;
    assert(send(&g,12,231)==ACCEPT&&tyreSetAt(&r,19).compound==17&&tyreSetAt(&r,19).life==16);

    says(REQUEST_OVERTAKE,"Data unavailable.");
    assert(send(&x,16,sizeof x)==ACCEPT);
    says(REQUEST_OVERTAKE,"No overtake mode on this car.");
    x.cars[ME]=(Extra){.rules=1,.aero=1,.aeroAllowed=1,.overtakeIn=350};
    assert(send(&x,16,sizeof x)==ACCEPT&&r.aeroStraight&&r.aeroAllowed);
    says(REQUEST_OVERTAKE,"Overtake mode in 350 meters.");
    x.cars[ME].overtakeAllowed=1; send(&x,16,sizeof x);
    says(REQUEST_OVERTAKE,"Overtake mode available.");
    x.cars[ME].overtakeActive=1; send(&x,16,sizeof x);
    says(REQUEST_OVERTAKE,"Overtake mode active.");
    now+=3.1;
    says(REQUEST_OVERTAKE,"Data unavailable.");

    // Time trial. The three records are a byte longer than in 2025.
    static uint8_t trial[104], motion[273];
    trial[29+24]=1; trial[29+3]=0x10; trial[29+4]=0x27; trial[29+7]=7;
    trial[29+50+24]=0; trial[29+50+3]=9;
    assert(send(trial,14,sizeof trial)==ACCEPT);
    assert(r.best.lapMS==10000&&r.best.sectorMS[0]==7&&!r.personal.lapMS&&!r.rival.lapMS);
    float ratio=-0.5f, slide=0.2f;
    memcpy(motion+29+64+8,&ratio,4); memcpy(motion+29+80,&slide,4);
    assert(send(motion,13,sizeof motion)==ACCEPT&&r.slip[2]<-0.4f&&r.slipAngle[0]>0.1f);
    s.type=18; send(&s,1,sizeof s); assert(r.timeTrial&&!r.race);
    s.type=15; send(&s,1,sizeof s); assert(!r.timeTrial&&r.race);
    // Heading +x, right is +z, as in a real recording. Slot 20 is ahead on the left.
    static Motions m;
    for(int i=0;i<24;i++)m.cars[i]=(Motion){.at={0,0,500},.speed={60},.ahead={32767},.right={0,0,32767}};
    m.cars[ME]=(Motion){.at={100,5,200},.speed={60},.ahead={32767},.right={0,0,32767}};
    m.cars[20]=(Motion){.at={104,5,197.5f},.speed={55},.ahead={32767},.right={0,0,32767}};
    m.cars[21]=m.cars[20]; m.cars[21].at[1]=12;      // On a bridge.
    m.cars[22]=m.cars[20]; m.cars[22].ahead[0]=-32767; // Coming the other way.
    assert(send(&m,0,sizeof m)==ACCEPT&&r.rolling==60);
    Near left=nearAt(&r,20);
    assert(left.usable&&left.along==4&&left.across==-2.5f&&left.closing==-5);
    assert(!nearAt(&r,21).usable&&!nearAt(&r,22).usable&&!nearAt(&r,ME).usable&&!nearAt(&r,24).usable);
    m.cars[ME].speed[0]=20; m.cars[ME].speed[2]=40; // Spinning.
    assert(send(&m,0,sizeof m)==ACCEPT&&!r.rolling&&!nearAt(&r,20).usable);

    // Sizes and player slots never cross over between formats.
    Race before=r;
    assert(send(&l,2,1285)==-1);
    ((Header *)&l)->player=24;
    assert(feed(&r,(uint8_t *)&l,sizeof l,now)==-1);
    ((Header *)&l)->format=2024;
    assert(feed(&r,(uint8_t *)&l,sizeof l,now)==-1);
    uint8_t old[1460];
    int n=demoPacket(0,2,old,sizeof old);
    old[27]=22;
    assert(feed(&r,old,n,now)==-1);
    old[6]=16;old[27]=0;
    assert(feed(&r,old,269,now)==0);
    assert(!memcmp(&before,&r,sizeof r));

    // Switching the game to 2025 in the same session drops every 2026 reading.
    old[6]=2;old[7]=77;old[23]=255;
    assert(feed(&r,old,n,now)==CANCEL_CALL&&r.format==2025&&r.pos==6&&!r.rules26&&!fresh(&r,1,now));
    says(REQUEST_OVERTAKE,"Overtake mode needs UDP format 2026.");
    puts("2026 format tests passed.");
}
