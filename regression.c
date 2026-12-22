#include "Race.h"
#include <stdio.h>
#include <string.h>

static int failures;
#define check(test) do {if(!(test)){printf("FAIL %d: %s\n",__LINE__,#test);failures++;}} while(0)

int main(void){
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
    if(!failures)puts("Regression tests passed.");
    return failures?1:0;
}
