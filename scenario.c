#include "Race.h"
#include <assert.h>
#include <math.h>
#include <string.h>
#include <stdio.h>

static void demo(void){
    uint8_t p[1460];
    Race r={0};
    int ids[]={1,6,7,10,11,2,3};
    const int expected[]={FULL_SC,RETURN_SC,LAP_CALL,WING,TIME_PENALTY};
    char text[256];int count=0;
    for(int tick=0;tick<360;tick++){
        double t=10+tick/10.;
        for(int j=0;j<7;j++){
            int n=demoPacket(tick,ids[j],p,sizeof p);
            if(!n)continue;
            int event=feed(&r,p,n,t);
            assert(event>0);
            if(event==ACCEPT||event==CANCEL_CALL)continue;
            assert(count<5&&event==expected[count]);count++;
            assert(radioLine(&r,event,t,text,sizeof text)>0);
            printf("Demo +%.1f   %s\n",t-10,text);
            if(event==LAP_CALL)assert(strstr(text,"next lap"));
        }
        if(tick==100)assert(!windowOK(&r,t));
        if(tick==130)assert(r.returning);
        if(tick==170)assert(!r.returning&&windowOK(&r,t));
        if(tick==0){
            assert(r.compound==17&&r.age==2&&r.energy==2560000&&r.temp[3]==98);
            assert(r.bestMS==87500&&r.lastMS==87921&&r.behind==1230&&r.gap==900);
            assert(radioLine(&r,REQUEST_ERS,t,text,sizeof text)>0&&strstr(text,"64 percent"));
            assert(radioLine(&r,REQUEST_GAPS,t,text,sizeof text)>0&&strstr(text,"1.23 behind"));
        }
    }
    assert(count==5);
    for(int q=REQUEST_GAPS;q<=REQUEST_STATUS;q++){
        assert(radioLine(&r,q,46,text,sizeof text)>0&&!strstr(text,"unavailable"));
        assert(radioLine(&r,q,50,text,sizeof text)>0);
        assert(strstr(text,"unavailable")||strstr(text,"No confirmed"));
    }
}
static void boundaries(void){
    Race r={0};uint8_t p[1460];
    for(int id=1;id<12;id++){
        int n=demoPacket(130,id,p,sizeof p);
        if(!n)continue;
        for(int len=0;len<n;len++)assert(feed(&r,p,len,10)<=0);
        assert(!r.uid);
    }
    int n=demoPacket(1,7,p,sizeof p);
    memmove(p+29+21*55,p+29,55);p[27]=21;
    assert(feed(&r,p,n,10)==CANCEL_CALL&&r.energy==2558500);
    float bad=NAN;
    memcpy(p+29+21*55+37,&bad,4);p[7]=80;
    assert(feed(&r,p,n,11)==0&&r.uid==42);
    n=demoPacket(2,11,p,sizeof p);p[29]=1;
    assert(feed(&r,p,n,11)==0);
    p[29]=0;p[30]=p[32]=100;p[36+99*14]=25;p[36+99*14+13]=1;
    assert(feed(&r,p,n,11)==CANCEL_CALL&&r.player==0&&r.bestMS==25&&!fresh(&r,7,11));
    p[23]=3;p[32]=101;
    assert(feed(&r,p,n,11)==ACCEPT&&!r.bestMS);
    n=demoPacket(0,1,p,sizeof p);assert(feed(&r,p,n,11)==ACCEPT);
    n=demoPacket(1,2,p,sizeof p);assert(feed(&r,p,n,11)==ACCEPT);
    n=demoPacket(130,3,p,sizeof p);memcpy(p+29,"RDFL",4);
    assert(feed(&r,p,n,11)==RED_FLAG&&!windowOK(&r,11));
    memcpy(p+29,"LGOT",4);assert(feed(&r,p,n,11)==ACCEPT&&windowOK(&r,11));
    n=demoPacket(2,1,p,sizeof p);p[153]=2;
    assert(feed(&r,p,n,11)==VIRTUAL_SC);
    n=demoPacket(131,3,p,sizeof p);
    if(!n)n=demoPacket(130,3,p,sizeof p);
    p[33]=2; p[23]=131;
    assert(feed(&r,p,n,11)==END_VSC);
    assert(feed(&r,p,n,11)==ACCEPT);
    n=demoPacket(3,1,p,sizeof p);p[7]=43;
    assert(feed(&r,p,n,12)==CANCEL_CALL);
    p[7]=42;assert(feed(&r,p,n,12)==0&&r.uid==43);
}
int main(void){ demo(); boundaries();puts("Scenario tests passed."); }
