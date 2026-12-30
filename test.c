#include "Race.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
int main(void){
    Race s={0};
    uint8_t p[1352]={233,7,[5]=1,[7]=1,[27]=2};
    uint8_t *l=p+29+2*57;
    double t=10;
    #define send(id,size) (p[6]=id,++p[23],feed(&s,p,size,t))
    p[32]=20;p[35]=15;p[682]=5;
    assert(send(1,753)==3);
    l[32]=6;l[33]=3;l[45]=2;l[14]=250;l[15]=1;
    assert(send(2,1285)==1&&s.gap==506);
    assert(lapRadioKind(&s,t,1)==0 && lapRadioKind(&s,t,0)==LAP_CALL);
    l[33]++;
    assert(send(2,1285)==2&&windowOK(&s,t));
    assert(lapRadioKind(&s,t,1)==REQUEST_PLAN);
    assert(lapRadioKind(&s,t+3,1)==0);
    Race wet=s; wet.rain=1;
    assert(lapRadioKind(&wet,t,1)==0);
    Race onPlan=s; onPlan.lap=5;
    assert(lapRadioKind(&onPlan,t,1)==REQUEST_PLAN);
    onPlan.caution=1;
    assert(lapRadioKind(&onPlan,t,1)==0 && lapRadioKind(&onPlan,t,0)==0);
    assert(feed(&s,p,1285,t)==0&&send(2,1285)==1);
    l[0]=0x94;l[1]=0x56;l[2]=1;l[38]=10;
    assert(send(2,1285)==TIME_PENALTY&&s.lastMS==87700&&s.penalty==10);
    p[153]=1;assert(send(1,753)==4&&!windowOK(&s,t));
    assert(send(1,753)==1);
    p[153]=2;assert(send(1,753)==5);
    l[33]++;assert(send(2,1285)==1);
    l[33]--;assert(send(2,1285)==3);
    p[153]=0;assert(send(1,753)==1);
    p[29]=4;assert(send(1,753)==3&&!windowOK(&s,t));p[29]=0;
    p[682]=0;assert(send(1,753)==1&&!windowOK(&s,t));
    p[682]=5;assert(send(1,753)==1);
    l[34]=1;assert(send(2,1285)==3&&!windowOK(&s,t));
    l[34]=0;assert(send(2,1285)==1&&!windowOK(&s,t));
    p[682]=12;assert(send(1,753)==1&&windowOK(&s,t));
    l[33]=3;assert(send(2,1285)==3);l[33]=4;assert(send(2,1285)==1);
    t+=3;assert(!windowOK(&s,t));l[33]++;assert(send(2,1285)==1);
    memset(p+29,0,1323);
    float value=42;memcpy(p+29+92+8,&value,4);
    assert(send(10,1041)==1&&s.wheel==2&&s.wear==42&&s.tyres[2]==42);
    p[149]=99;assert(send(6,1352)==1&&s.speed==99);
    assert(radioClear(&s,t)&&!radioClear(&s,t+0.4));
    float input=-0.5f;
    memcpy(p+149+6,&input,4);
    assert(send(6,1352)==1&&!radioClear(&s,t));
    memset(p+149+6,0,4);
    t+=0.2;assert(send(6,1352)==1&&!radioClear(&s,t));
    t+=0.4;assert(send(6,1352)==1&&radioClear(&s,t));
    input=0.8f;memcpy(p+149+10,&input,4);
    assert(send(6,1352)==1&&!radioClear(&s,t));
    assert(send(2,1284)==-1);p[27]=22;assert(send(2,1285)==-1);
    p[27]=0;p[7]=2;assert(send(1,753)==3&&!s.lap);
    // Forecast samples: session type, minutes, weather, then the rain chance in the last byte.
    memset(p+29,0,724); p[29]=4; p[35]=15; p[155]=4;
    memcpy(p+156,(uint8_t[]){15,5,3,30,0,20,0,70, 10,10,3,30,0,20,0,90, 15,30,4,30,0,20,0,80, 15,45,9,30,0,20,0,80},32);
    p[27]=0; assert(send(1,753)==CANCEL_CALL);
    // Another session's sample and an unknown weather code are dropped.
    assert(s.weather==4&&s.rain&&s.forecasts==2&&forecastAt(&s,0).minutes==5&&forecastAt(&s,0).chance==70);
    assert(forecastAt(&s,1).weather==HEAVY_RAIN&&forecastAt(&s,2).minutes==0&&forecastAt(&s,-1).minutes==0);
    puts("Race tests passed");
}
