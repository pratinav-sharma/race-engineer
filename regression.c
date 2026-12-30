#include "Race.h"
#include <stdio.h>
#include <string.h>

static int failures;
#define check(test) do {if(!(test)){printf("FAIL %d: %s\n",__LINE__,#test);failures++;}} while(0)

int main(void){
    Race projection={0};
    uint8_t field[1460];
    int nfield=demoPacket(0,2,field,sizeof field);
    uint8_t *driver=field+29, *rival=driver+114;
    driver[37]=1;
    rival[0]=0x80;rival[1]=0x38;rival[2]=1; // 80000 ms
    for(int j=0;j<3;j++){
        uint8_t *car=driver+57*(j+3);
        car[32]=(uint8_t)(7+j);car[33]=3;car[45]=2;
        car[14]=0x10;car[15]=0x27; // 10s intervals
    }
    driver[57+45]=0;
    feed(&projection,field,nfield,1);
    check(projection.rivalCar==3&&projection.rivalLastMS==80000);
    check(projection.resultStatus==2&&projection.invalidLap&&projection.rivalLap==3);
    check(!projection.trafficPosition);
    setPitLoss(&projection,22000);
    check(projection.trafficPosition==8&&projection.trafficAheadMS==2000&&projection.trafficBehindMS==8000);
    setPitLoss(&projection,10000);
    check(projection.trafficPosition==6&&projection.trafficBehindMS==0&&projection.trafficAheadMS==10900);
    setPitLoss(&projection,31000);
    check(!projection.trafficPosition&&projection.trafficBehindMS==-1);
    setPitLoss(&projection,22000);
    field[23]++;driver[57*4+34]=1;rival[33]=4;
    feed(&projection,field,nfield,2);
    check(!projection.trafficPosition&&projection.rivalCar==3&&!projection.aheadCar);
    field[23]++;driver[57*4+34]=0;rival[33]=3;
    feed(&projection,field,nfield,3);
    check(projection.trafficPosition==8);
    field[23]++;field[7]++;
    feed(&projection,field,nfield,4);
    check(!projection.pitLossMS&&!projection.trafficPosition);

    Race battle={0};
    uint8_t lap[1460];
    int size=demoPacket(1,2,lap,sizeof lap);
    feed(&battle,lap,size,1);
    check(battle.aheadCar==3&&battle.behindCar==2);
    uint8_t *rear=lap+29+57, *front=rear+57;
    front[34]=1;rear[33]--;lap[23]++;
    feed(&battle,lap,size,1.1);
    check(!battle.aheadCar&&!battle.behindCar&&battle.behind==1231);
    front[34]=0;rear[33]++;lap[23]++;
    memcpy(front+57,front,57);memcpy(front+114,rear,57);
    feed(&battle,lap,size,1.2);
    check(!battle.aheadCar&&!battle.behindCar&&!battle.behind);
    front[45]=rear[45]=0;lap[23]++;
    feed(&battle,lap,size,1.3);
    check(battle.aheadCar==4&&battle.behindCar==5);
    memset(lap+29+14,0,3);memset(front+114+14,0,3);lap[23]++;
    feed(&battle,lap,size,1.4);
    check(!battle.aheadCar&&!battle.behindCar);

    Race r={0};
    uint8_t p[1460];
    int n=demoPacket(0,1,p,sizeof p);
    feed(&r,p,n,1);
    n=demoPacket(0,2,p,sizeof p);
    feed(&r,p,n,1);
    check(windowOK(&r,1));
    // Game updates strategy before the player leaves pit lane.
    p[23]=1;p[63]=1;feed(&r,p,n,1.1);
    n=demoPacket(1,1,p,sizeof p);p[682]=11;p[683]=12;
    feed(&r,p,n,1.2);
    n=demoPacket(2,2,p,sizeof p);p[63]=2;p[64]=1;
    feed(&r,p,n,1.3);
    check(!windowOK(&r,1.3));
    p[23]=3;p[63]=0;feed(&r,p,n,1.4);
    check(windowOK(&r,1.4)&&r.ideal==11);

    // Invalid timing marker must not be spoken as a multi-million-second lap.
    p[23]=4;memset(p+29,255,4);feed(&r,p,n,1.5);
    char text[256];
    radioLine(&r,REQUEST_PACE,1.5,text,sizeof text);
    check(strstr(text,"unavailable")!=NULL);

    // Transition directly from a returning VSC to a full safety car.
    n=demoPacket(3,1,p,sizeof p);p[153]=2;
    check(feed(&r,p,n,1.6)==VIRTUAL_SC);
    n=demoPacket(130,3,p,sizeof p);p[33]=2;
    check(feed(&r,p,n,1.7)==END_VSC);
    n=demoPacket(4,1,p,sizeof p);p[153]=1;
    check(feed(&r,p,n,1.8)==FULL_SC);
    check(!r.returning);
    n=demoPacket(130,3,p,sizeof p);p[23]=131;
    check(feed(&r,p,n,1.9)==RETURN_SC);
    // Repeated red flag should not silence speech started by the first one.
    memcpy(p+29,"RDFL",4);p[23]=132;
    check(feed(&r,p,n,2)==RED_FLAG);
    check(feed(&r,p,n,2.1)<=ACCEPT);

    // New player car index must not carry over the original player's telemetry.
    n=demoPacket(2,10,p,sizeof p);
    feed(&r,p,n,2.2);
    n=demoPacket(5,2,p,sizeof p);p[27]=1;
    feed(&r,p,n,2.3);
    check(!fresh(&r,10,2.3));
    // Contact, penalty and intervention arrive together. Keep both reports.
    AlertQueue alerts={0};
    Race live={.uid=10,.race=1,.active=1,.leftWing=25,.penalty=10};
    live.seen[1]=live.seen[2]=live.seen[10]=10;
    check(nextAlert(&alerts,&live,FULL_SC,10)==FULL_SC);
    check(nextAlert(&alerts,&live,WING,10.1)==0);
    check(nextAlert(&alerts,&live,TIME_PENALTY,10.2)==0);
    check(nextAlert(&alerts,&live,0,12)==WING);
    live.seen[1]=live.seen[2]=live.seen[10]=15;
    check(nextAlert(&alerts,&live,0,15.5)==TIME_PENALTY);
    check(nextAlert(&alerts,&live,0,15.6)==0);
    check(nextAlert(&alerts,&live,WING,15.7)==0);
    live.seen[1]=live.seen[2]=live.seen[10]=18;
    live.leftWing=0;
    check(nextAlert(&alerts,&live,0,18.5)==0);
    check(nextAlert(&alerts,&live,FULL_SC,19)==FULL_SC);
    check(nextAlert(&alerts,&live,TIME_PENALTY,19.2)==0);
    live.uid=11;
    live.seen[1]=live.seen[2]=21;
    check(nextAlert(&alerts,&live,0,21.5)==0);
    // Tyre sets are read only for the player's own car.
    Race garage={0};
    n=demoPacket(0,12,p,sizeof p);
    check(n==231&&feed(&garage,p,n,1)>0);
    check(tyreSetAt(&garage,0).fitted&&tyreSetAt(&garage,2).compound==18&&tyreSetAt(&garage,2).life==20);
    check(tyreSetAt(&garage,2).available&&!tyreSetAt(&garage,4).available&&!tyreSetAt(&garage,20).life);
    p[23]=1;p[29]=3;p[55]=99;
    check(feed(&garage,p,n,1.1)==0&&tyreSetAt(&garage,2).life==20);
    n=demoPacket(2,7,p,sizeof p);p[29+55*4+26]=16;p[29+55*4+27]=9;
    feed(&garage,p,n,1.2);
    n=demoPacket(2,2,p,sizeof p);
    feed(&garage,p,n,1.2);
    n=demoPacket(2,1,p,sizeof p);p[36]=7;
    feed(&garage,p,n,1.2);
    check(carAt(&garage,4).compound==16&&carAt(&garage,4).age==9&&!carAt(&garage,24).position);
    check(carAt(&garage,1).position==7&&carAt(&garage,1).gap==1232&&carAt(&garage,1).active);
    check(garage.trackLength==5000&&garage.trackId==7);
    // Flash back to before a stop and the old target counts again.
    garage.blocked=12;garage.stops=1;
    n=demoPacket(3,2,p,sizeof p);
    check(feed(&garage,p,n,1.3)>0&&!garage.stops&&!garage.blocked);
    // Our race plan replaces the game's window until a stop, then hands it back.
    Race own={0};
    n=demoPacket(0,2,p,sizeof p);feed(&own,p,n,1);
    n=demoPacket(0,1,p,sizeof p);feed(&own,p,n,1);
    check(own.ideal==5&&own.rejoin==12);
    setRacePlan(&own,1,8,10,18);
    char line[128];
    radioLine(&own,REQUEST_PLAN,1,line,sizeof line);
    check(!strcmp(line,"Planned stop lap 8 for hards.")&&!own.rejoin);
    n=demoPacket(1,1,p,sizeof p);feed(&own,p,n,1.1);
    check(own.ideal==8&&own.latest==10&&own.gameIdeal==5);
    // A race followed by a second one that weekend is a sprint.
    check(!own.sprint);
    n=demoPacket(1,1,p,sizeof p);p[23]=9;p[732]=2;p[733]=15;p[734]=16;feed(&own,p,n,1.1);
    check(own.sprint);
    setRacePlan(&own,0,0,0,0);
    radioLine(&own,REQUEST_PLAN,1.1,line,sizeof line);
    check(!strcmp(line,"No more stops planned.")&&!windowOK(&own,1.1));
    setRacePlan(&own,1,8,10,18);
    n=demoPacket(2,2,p,sizeof p);p[29+34]=1;feed(&own,p,n,1.2);
    check(!own.ownPlan&&!own.ownCompound&&own.ideal==5&&own.blocked==5);
    // Tyre set pace is signed.
    n=strategyPacket(0,12,p,sizeof p);
    check(feed(&garage,p,n,1.4)>0&&setPaceAt(&garage,3).deltaMS==-1000&&setPaceAt(&garage,3).usable==2);
    check(setPaceAt(&garage,0).wear==20&&!setPaceAt(&garage,20).usable);
    if(!failures)puts("Regression tests passed.");
    return failures?1:0;
}
