#include "Race.h"
#include <string.h>
#include <math.h>
#include <stdio.h>

// EA F1 25 UDP v3 and 2026 Season Pack v1.2. Offsets are packed, little endian.
// Never cast unaligned bytes. Every field read here has the same offset within a
// car record in both formats. Only grid size, packet size and four strides differ.
typedef struct { int cars, telemetry, status, motion, trial, sizes[PACKETS]; } Layout;
static const Layout season25={22,60,55,60,24,{[0]=1349,[1]=753,[2]=1285,[3]=45,[6]=1352,[7]=1239,[10]=1041,[11]=1460,[12]=231,[13]=273,[14]=101}};
static const Layout season26={24,59,59,54,25,{[0]=1325,[1]=926,[2]=1399,[3]=45,[6]=1448,[7]=1445,[10]=1133,[11]=1460,[12]=231,[13]=273,[14]=104,[16]=269}};
static const Layout *layout(int format){
    return format==2025?&season25:format==2026?&season26:NULL;
}
static uint16_t u16(const uint8_t *p){return (uint16_t)(p[0]+256u*p[1]);}
static unsigned u32(const uint8_t *p){return u16(p)+((uint32_t)u16(p+2)<<16);}
static float real32(const uint8_t *p){
    uint32_t bits=u32(p);
    float x;
    memcpy(&x,&bits,sizeof x);
    return x;
}
Car carAt(const Race *r,int slot){return slot>=0&&slot<MAX_CARS?r->field[slot]:(Car){0};}
TyreSet tyreSetAt(const Race *r,int index){
    return index>=0&&index<TYRE_SETS?r->sets[index]:(TyreSet){0};
}
Forecast forecastAt(const Race *r,int index){
    return index>=0&&index<r->forecasts&&index<FORECASTS?r->forecast[index]:(Forecast){0};
}
Near nearAt(const Race *r,int slot){return slot>=0&&slot<MAX_CARS?r->near[slot]:(Near){0};}
SetPace setPaceAt(const Race *r,int index){
    return index>=0&&index<TYRE_SETS?r->paces[index]:(SetPace){0};
}
int modernF1(const Race *r){return r->formula==0||r->formula==13;} // 13 is F1 26.
int fresh(const Race *r,int id,double now){
    return id>=0 && id<PACKETS && r->seen[id]>0 && now>=r->seen[id] && now-r->seen[id]<3;
}
// Wait for settled steering and braking, and never infer a straight from lost telemetry.
int radioClear(const Race *r,double now){
    return fresh(r,6,now) && now-r->seen[6]<0.35 && now>=r->busyUntil;
}
static int running(const Race *r,double now){
    return fresh(r,1,now)&&fresh(r,2,now)&&r->active&&r->race&&!r->paused&&!r->red;
}
int lapRadioKind(const Race *r,double now,int quiet){
    if(!running(r,now)||r->pit||r->caution)return 0;
    if(!quiet)return LAP_CALL;
    return windowOK(r,now)&&r->ideal<=r->lap+1 ? REQUEST_PLAN : 0;
}
int windowOK(const Race *r,double now){
    return running(r,now)&&!r->pit&&!r->caution&&!r->rain&&!r->blocked&&r->lap>0&&
        r->ideal>=r->lap&&r->ideal<r->total&&(!r->latest||r->latest>=r->ideal);
}
static int gapMS(const uint8_t *a){
    return a[16]<60 && u16(a+14)<60000 ? (int)u16(a+14)+60000*a[16] : 0;
}
static void updatePlan(Race *r){
    if(r->ownPlan){
        if(r->gameBlocked&&!r->pit&&r->gameIdeal>r->lap&&r->gameIdeal!=r->gameBlocked)r->gameBlocked=0;
        return;
    }
    if(r->blocked&&!r->pit&&r->ideal>r->lap&&r->ideal!=r->blocked)r->blocked=0;
}
static void useWindow(Race *r){
    if(!r->ownPlan){
        r->ideal=r->gameIdeal; r->latest=r->gameLatest;
    }
    // The game only estimates the rejoin for its own lap.
    r->rejoin=r->ideal==r->gameIdeal?r->gameRejoin:0;
}
void setRacePlan(Race *r,int stops,int ideal,int latest,int compound){
    // Remember a game target already served, so it stays silent if ours is withdrawn.
    if(stops>=0&&!r->ownPlan)r->gameBlocked=r->blocked;
    if(stops<0&&r->ownPlan)r->blocked=r->gameBlocked;
    r->ownWorn=0;
    r->ownPlan=stops>=0; r->ownStops=stops>0?stops:0; r->ownCompound=stops>0?compound:0;
    if(r->ownPlan){
        r->ideal=stops?ideal:0; r->latest=stops?latest:0;
        r->blocked=0; // Our plan already counts the stops made.
    }
    useWindow(r);
}
static int session(Race *r,const uint8_t *p,double now){
    int previous=r->caution, suppress=r->paused||r->rain||r->caution;
    r->trackLength=u16(p+33); r->trackId=(int8_t)p[36];
    r->total=p[32]; r->race=p[35]>=15&&p[35]<=17; r->timeTrial=p[35]==18; r->formula=p[37];
    r->paused=p[43]||p[44]; r->rain=p[29]>=LIGHT_RAIN; r->caution=p[153];
    r->gameIdeal=p[682]; r->gameLatest=p[683]; r->gameRejoin=p[684];
    useWindow(r);
    // The weekend list names each session type. A race with another still to come is the sprint.
    r->sprint=0;
    if(p[35]==15)for(int j=0;j<p[732]&&j<12;j++)if(p[733+j]==16)r->sprint=1;
    r->weather=p[29]; r->forecasts=0;
    // Samples cover the whole weekend. Keep the ones for the session being driven.
    for(int j=0;j<p[155]&&j<64&&r->forecasts<FORECASTS;j++){
        const uint8_t *sample=p+156+8*j;
        if(sample[0]!=p[35]||sample[2]>STORM||sample[7]>100)continue;
        r->forecast[r->forecasts++]=(Forecast){sample[1],sample[2],sample[7]};
    }
    updatePlan(r);
    if(previous!=r->caution)r->returning=0;
    if(running(r,now)&&previous!=r->caution){
        if(r->caution==1)return FULL_SC;
        if(r->caution==2)return VIRTUAL_SC;
    }
    return !suppress&&(r->paused||r->caution||r->rain)?CANCEL_CALL:ACCEPT;
}
// Project a stop against the current train, holding every other car fixed.
// Stop at the first missing interval. Never invent the back of the grid.
void setPitLoss(Race *r,int lossMS){
    r->pitLossMS=lossMS>=5000&&lossMS<=90000?lossMS:0;
    r->trafficPosition=0;
    r->trafficAheadMS=r->trafficBehindMS=-1;
    if(!r->pitLossMS||r->pos<1||r->pos>MAX_CARS||!r->active||r->pit)return;
    int delta=lossMS;
    for(int pos=r->pos+1;pos<=MAX_CARS;pos++){
        int gap=r->intervals[pos];
        if(gap<=0)return;
        if(gap>=delta){
            r->trafficPosition=pos-1;
            r->trafficBehindMS=gap-delta;
            // The car already ahead would be farther away by the pit loss.
            if(pos==r->pos+1){
                if(r->aheadCar)r->trafficAheadMS=r->gap+lossMS;
            }else r->trafficAheadMS=delta;
            return;
        }
        delta-=gap;
    }
}
static int laps(Race *r,const uint8_t *p,int index,double now){
    const int cars=layout(r->format)->cars;
    const uint8_t *a=p+29+57*index;
    int prev=r->lap, penalty=r->penalty, pit=r->pit, active=r->active;
    r->lap=a[33];r->pos=a[32];r->pit=a[34];r->active=a[45]==2;
    r->lapDistance=real32(a+20); r->currentMS=u32(a+4); r->sector=a[36];
    r->resultStatus=a[45]; r->invalidLap=a[37]!=0;
    r->rivalCar=r->rivalLap=r->rivalLastMS=r->rivalStops=r->rivalInvalid=0;
    memset(r->intervals,0,sizeof r->intervals);
    int counts[MAX_CARS+1]={0};
    r->lastMS=u32(a)==UINT32_MAX?0:u32(a);r->penalty=a[38];r->warnings=a[39];
    r->gap=r->pos>1?gapMS(a):0;
    r->toLeader=r->pos>1&&a[19]<60&&u16(a+17)<60000?(int)u16(a+17)+60000*a[19]:0;
    r->behind=0;
    r->aheadCar=r->behindCar=0;
    int fronts=0, rears=0;
    for(int j=0;j<cars;j++){
        const uint8_t *other=p+29+57*j;
        Car *car=&r->field[j];
        unsigned last=u32(other);
        car->position=other[32]; car->lap=other[33]; car->pit=other[34]; car->stops=other[35];
        car->active=other[45]==2; car->gap=gapMS(other); car->penalties=other[41]+other[42]; car->distance=real32(other+24);
        car->lastMS=last>0&&last<3600000?(int)last:0;
        if(other[45]!=2||r->pos<1||r->pos>cars)continue;
        // Only compare active rivals on the same lap and outside pit lane.
        // Keep raw gap readouts separate from this stricter trend check.
        int comparable=other[33]==r->lap&&!other[34];
        int pos=other[32];
        if(pos>r->pos&&pos<=cars){
            counts[pos]++;
            r->intervals[pos]=counts[pos]==1&&comparable?gapMS(other):0;
        }
        if(r->pos>1&&other[32]==r->pos-1){
            if(!other[34]){
                r->rivalCar=j+1; r->rivalLap=other[33];
                unsigned ms=u32(other);
                r->rivalLastMS=ms>0&&ms<3600000?(int)ms:0;
                r->rivalStops=other[35]; r->rivalInvalid=other[37]!=0;
            }
            fronts++;
            if(comparable&&r->gap)r->aheadCar=j+1;
        }
        if(r->pos<cars&&other[32]==r->pos+1){
            rears++;
            r->behind=gapMS(other);
            if(comparable&&r->behind)r->behindCar=j+1;
        }
    }
    if(fronts!=1){
        r->aheadCar=r->rivalCar=r->rivalLap=r->rivalLastMS=r->rivalStops=r->rivalInvalid=0;
    }
    setPitLoss(r,r->pitLossMS);
    if(rears!=1)r->behindCar=r->behind=0;
    // Freeze only the pre-stop target. A new target can arrive while still in pit lane.
    if(!pit&&(r->pit||(prev>0&&a[35]>r->stops))){
        if(r->ownPlan)setRacePlan(r,-1,0,0,0);
        r->blocked=r->ideal?r->ideal:-1;
    }
    // A flashback to before the stop means it is still to come.
    if(a[35]<r->stops)r->blocked=r->gameBlocked=0;
    updatePlan(r);
    r->stops=a[35];
    if(r->lap<prev){
        r->seen[11]=0;
        return CANCEL_CALL;
    }
    if((r->pit&&!pit)||(!r->active&&active))return CANCEL_CALL;
    if(!running(r,now)||!active||r->pit)return ACCEPT;
    if(r->penalty>penalty&&r->penalty<255)return TIME_PENALTY;
    if(!r->caution&&prev>0&&r->lap==prev+1&&r->lap>r->called&&r->pos>0&&r->pos<=cars){
        r->called=r->lap;
        return LAP_CALL;
    }
    return ACCEPT;
}
// Three records in a row: this session's best, the all-time best and the rival's.
static LapRecord record(const uint8_t *a,int size){
    const uint8_t *times=a+size-22; // The team field before the times grew by a byte in 2026.
    LapRecord best={0};
    if(!a[size-1]||!u32(times)||u32(times)>3600000)return best;
    best.lapMS=u32(times);
    for(int j=0;j<3;j++)best.sectorMS[j]=u32(times+4+4*j);
    return best;
}
typedef struct { float at[3], speed[3], ahead[3], right[3]; } Pose;
static float dot(const float *a,const float *b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2];}
static int pose(const uint8_t *p,Pose *out){
    for(int j=0;j<3;j++){
        out->at[j]=real32(p+4*j); out->speed[j]=real32(p+12+4*j);
        out->ahead[j]=(int16_t)u16(p+24+2*j)/32767.f; out->right[j]=(int16_t)u16(p+30+2*j)/32767.f;
        if(!isfinite(out->at[j])||!isfinite(out->speed[j]))return 0;
    }
    return fabsf(dot(out->ahead,out->ahead)-1)<0.1f&&fabsf(dot(out->right,out->right)-1)<0.1f;
}
// The game gives each car its own forward and right direction. Real 2026 recordings
// agree with the steering on which way is right.
static void motion(Race *r,const uint8_t *cars){
    const Layout *l=layout(r->format);
    Pose me, car;
    memset(r->near,0,sizeof r->near);
    r->rolling=0;
    if(!pose(cars+l->motion*r->player,&me))return;
    float forward=dot(me.speed,me.ahead);
    // Sideways in a slide, left and right no longer mean what the driver sees.
    if(forward<=0||forward*forward<0.7f*dot(me.speed,me.speed))return;
    r->rolling=forward;
    for(int j=0;j<l->cars;j++){
        if(j==r->player||!pose(cars+l->motion*j,&car))continue;
        float apart[3], drift[3];
        for(int k=0;k<3;k++){apart[k]=car.at[k]-me.at[k]; drift[k]=car.speed[k]-me.speed[k];}
        // A bridge, or the other half of a hairpin.
        if(fabsf(apart[1])>3||dot(car.ahead,me.ahead)<0.5f)continue;
        r->near[j]=(Near){.along=dot(apart,me.ahead),.across=dot(apart,me.right),
                          .closing=dot(drift,me.ahead),.usable=1};
    }
}
static int special(Race *r,const uint8_t *p,double now){
    if(!memcmp(p+29,"FLBK",4)){
        r->seen[11]=0; r->returning=0;
        return CANCEL_CALL;
    }
    if(!memcmp(p+29,"RDFL",4)){
        if(r->red)return ACCEPT;
        int announce=running(r,now);
        r->red=1;
        return announce?RED_FLAG:CANCEL_CALL;
    }
    if(!memcmp(p+29,"LGOT",4)||(!memcmp(p+29,"SCAR",4)&&p[34]==3)){
        r->red=0;
        return ACCEPT;
    }
    if(!memcmp(p+29,"SCAR",4)&&p[34]==1&&p[33]==r->caution&&
       (p[33]==1||p[33]==2)&&!r->returning&&running(r,now)){
        r->returning=1;
        return p[33]==1?RETURN_SC:END_VSC;
    }
    return ACCEPT;
}
int buttonState(const uint8_t *p,int n,ButtonState *out){
    if(!p||!out||n<29)return 0;
    const Layout *l=layout(u16(p));
    if(!l||n!=l->sizes[3]||p[5]!=1||p[6]!=3||memcmp(p+29,"BUTN",4))return 0;
    *out=(ButtonState){.uid=u32(p+7)|((uint64_t)u32(p+11)<<32),.frame=u32(p+23),.held=u32(p+33)};
    return 1;
}
int feed(Race *r,const uint8_t *p,int n,double now){
    if(!r||!p||n<29||!isfinite(now)||now<=0)return 0;
    int format=u16(p);
    const Layout *l=layout(format);
    if(!l)return -1;
    int id=p[6],i=p[27];
    if(id>=PACKETS||!l->sizes[id])return 0;
    if(n!=l->sizes[id]||p[5]!=1||i>=l->cars)return -1;
    if((id==11||id==12)&&p[29]!=i)return 0;
    if(id==3&&memcmp(p+29,"SCAR",4)&&memcmp(p+29,"FLBK",4)&&
       memcmp(p+29,"LGOT",4)&&memcmp(p+29,"RDFL",4))return 0;
    uint64_t uid=u32(p+7)|((uint64_t)u32(p+11)<<32);
    int changed=r->uid!=uid;
    // Changing the format in the game menu mid-session starts again from clean state.
    int reset=changed||r->player!=i||r->format!=format;
    if(changed&&uid&&uid==r->retired)return 0;
    unsigned f=u32(p+23);
    if(!changed&&r->seen[id]&&(f<r->frame[id]||(f==r->frame[id]&&id!=3)))return 0;
    // Commit only after validating the payload, including across session changes.
    Race next=reset?(Race){.uid=uid,.retired=changed?r->uid:r->retired,.player=i,.format=format}:*r;
    const uint8_t *a=p+29;
    int event=ACCEPT;
    switch(id){
    case 0:
        if(!isfinite(real32(a+l->motion*i))||!isfinite(real32(a+l->motion*i+8)))return 0;
        next.worldX=real32(a+l->motion*i); next.worldZ=real32(a+l->motion*i+8);
        motion(&next,a);
        break;
    case 1:
        event=session(&next,p,now);
        break;
    case 2:
        event=laps(&next,p,i,now);
        break;
    case 3:
        event=special(&next,p,now);
        break;
    case 6: {
        a+=l->telemetry*i;
        float steer=real32(a+6), brake=real32(a+10);
        if(!isfinite(steer)||!isfinite(brake)||fabsf(steer)>0.18f||brake>0.15f||brake<0)
            next.busyUntil=now+0.55;
        next.throttle=real32(a+2); next.brake=brake;
        if(!isfinite(next.throttle))next.throttle=0;
        if(!isfinite(brake))next.brake=0;
        next.steer=isfinite(steer)?steer:0;
        next.speed=u16(a); next.drs=a[18]==1;
        for(int j=0;j<4;j++)next.temp[j]=a[34+j];
        break;
    }
    case 7:
        for(int j=0;j<l->cars;j++){
            next.field[j].compound=a[l->status*j+26];
            next.field[j].age=a[l->status*j+27];
        }
        a+=l->status*i;
        next.fuel=real32(a+13); next.fuelTank=real32(a+5); next.allowed=a[22]==1;
        next.compound=a[26]; next.age=a[27];
        next.energy=real32(a+37); next.mode=a[41];
        if(!isfinite(next.fuelTank)||next.fuelTank<0||next.fuelTank>1000)next.fuelTank=0;
        if(!isfinite(next.energy)||next.energy<0||next.energy>10000000||
           !isfinite(next.fuel)||fabsf(next.fuel)>1000)return 0;
        break;
    case 10: {
        a+=46*i;
        float best=-1;
        for(int j=0;j<4;j++){
            float w=real32(a+4*j);
            if(!isfinite(w)||w<0||w>100)return 0;
            next.wearExact[j]=w;
            next.tyres[j]=(int)(w+0.5f);
            if(w>best){best=w;next.wheel=j;}
        }
        next.wear=(int)(best+0.5f);
        if(a[28]>100||a[29]>100)return 0;
        if(fresh(&next,10,now)&&running(&next,now)&&!next.pit&&
           (a[28]>next.leftWing||a[29]>next.rightWing))event=WING;
        next.leftWing=a[28];next.rightWing=a[29];
        break;
    }
    case 11: {
        int lap=p[32];
        next.bestMS=0;
        if(lap>0&&lap<=100&&lap<=p[30]){
            const uint8_t *record=p+36+14*(lap-1);
            if((record[13]&1)&&u32(record)!=UINT32_MAX)next.bestMS=u32(record);
        }
        break;
    }
    case 12:
        for(int j=0;j<TYRE_SETS;j++){
            const uint8_t *set=p+30+10*j;
            next.sets[j]=(TyreSet){.compound=set[1],.available=set[3]==1,.fitted=set[9]==1,.life=set[5]};
            next.paces[j]=(SetPace){.wear=set[2],.usable=set[6],.deltaMS=(int16_t)u16(set+7)};
        }
        break;
    case 13:
        // The player's car only.
        for(int j=0;j<4;j++){
            next.slip[j]=real32(a+64+4*j); next.slipAngle[j]=real32(a+80+4*j);
            if(!isfinite(next.slip[j])||!isfinite(next.slipAngle[j]))return 0;
        }
        break;
    case 14:
        next.best=record(a,l->trial);
        next.personal=record(a+l->trial,l->trial);
        next.rival=record(a+2*l->trial,l->trial);
        break;
    case 16:
        a+=10*i;
        next.aeroStraight=a[0]==1; next.aeroAllowed=a[1]==1;
        next.overtakeAllowed=a[4]==1; next.overtakeActive=a[5]==1;
        next.overtakeIn=u16(a+6); next.rules26=a[8]==1;
        break;
    }
    next.seen[id]=now;next.frame[id]=f;
    *r=next;
    return reset?CANCEL_CALL:event;
}

// The Mac receiver and iPhone share these radio rules and short replies.
int radioLine(const Race *r,int kind,double now,char *out,int capacity){
    if(capacity<=0||!out)return 0;
    size_t cap=(size_t)capacity;
    out[0]=0;
    if(!r)return 0;
    const char *wheels[]={"Rear left","Rear right","Front left","Front right"};
    char plan[100]="",tyre[75]="",battery[64]="",ahead[56]="",behind[56]="";
    if(windowOK(r,now)){
        const char *tires=!r->ownPlan?"":r->ownCompound==16?" for softs":r->ownCompound==17?" for mediums":r->ownCompound==18?" for hards":"";
        if(r->ideal==r->lap){
            if(r->rejoin>=1&&r->rejoin<=MAX_CARS)
                snprintf(plan,sizeof plan,"Planned stop this lap%s. Estimated rejoin P %d.",tires,r->rejoin);
            else snprintf(plan,sizeof plan,"Planned stop this lap%s.",tires);
        }else if(r->ideal==r->lap+1)snprintf(plan,sizeof plan,"Planned stop next lap%s.",tires);
        else snprintf(plan,sizeof plan,"Planned stop lap %d%s.",r->ideal,tires);
    }
    if(fresh(r,10,now))snprintf(tyre,sizeof tyre,"%s %d percent worn.",wheels[r->wheel],r->wear);
    if(fresh(r,7,now)){
        if(fresh(r,1,now)&&modernF1(r)&&r->energy<=4000000)
            snprintf(battery,sizeof battery,"Battery about %.0f percent.",r->energy/40000.0);
        else snprintf(battery,sizeof battery,"Energy %.2f megajoules.",r->energy/1e6);
    }
    if(fresh(r,2,now)){
        if(r->gap>0)snprintf(ahead,sizeof ahead,"%.2f ahead.",r->gap/1000.);
        if(r->behind>0)snprintf(behind,sizeof behind,"%.2f behind.",r->behind/1000.);
    }
    switch(kind){
    case FULL_SC:return snprintf(out,cap,"Safety car.");
    case VIRTUAL_SC:return snprintf(out,cap,"Virtual safety car.");
    case RETURN_SC:return snprintf(out,cap,"Safety car coming in.");
    case END_VSC:return snprintf(out,cap,"Virtual safety car ending.");
    case RED_FLAG:return snprintf(out,cap,"Red flag.");
    case TIME_PENALTY:
        if(fresh(r,2,now))return snprintf(out,cap,"Time penalties now %d seconds.",r->penalty);
        break;
    case WING:case REQUEST_DAMAGE:
        if(fresh(r,10,now))return snprintf(out,cap,"Front wing damage. Left %d, right %d percent.",r->leftWing,r->rightWing);
        break;
    case REQUEST_PLAN:
        if(*plan)return snprintf(out,cap,"%s",plan);
        if(fresh(r,1,now)&&(r->rain||r->caution||r->red))return snprintf(out,cap,"Conditions changed. Check strategy in game.");
        if(r->ownPlan&&!r->ideal)return snprintf(out,cap,"No more stops planned.");
        return snprintf(out,cap,"No confirmed pit window.");
    case REQUEST_ERS:
        if(*battery)return snprintf(out,cap,"%s",battery);
        break;
    case REQUEST_TYRES:
        if(*tyre)return snprintf(out,cap,"%s Rear pair %d and %d.",tyre,r->tyres[0],r->tyres[1]);
        break;
    case REQUEST_GAPS:
        if(*ahead||*behind)return snprintf(out,cap,"%s %s",ahead,behind);
        break;
    case REQUEST_OVERTAKE:
        if(r->format==2025)return snprintf(out,cap,"Overtake mode needs UDP format 2026.");
        if(!fresh(r,16,now))break;
        if(!r->rules26)return snprintf(out,cap,"No overtake mode on this car.");
        if(r->overtakeActive)return snprintf(out,cap,"Overtake mode active.");
        if(r->overtakeAllowed)return snprintf(out,cap,"Overtake mode available.");
        if(r->overtakeIn)return snprintf(out,cap,"Overtake mode in %d meters.",r->overtakeIn);
        return snprintf(out,cap,"Overtake mode not available.");
    case REQUEST_PACE:
        if(fresh(r,2,now)&&r->lastMS){
            if(fresh(r,11,now)&&r->bestMS)
                return snprintf(out,cap,"Last lap %.2f seconds. Best %.2f.",r->lastMS/1000.,r->bestMS/1000.);
            return snprintf(out,cap,"Last lap %.2f seconds.",r->lastMS/1000.);
        }
        break;
    case LAP_CALL:case REQUEST_STATUS:
        if(fresh(r,2,now)&&r->lap>0&&r->pos>0&&r->pos<=MAX_CARS){
            if(kind==LAP_CALL&&!running(r,now))return 0;
            if(*plan&&r->ideal<=r->lap+1)return snprintf(out,cap,"Lap %d, P %d. %s",r->lap,r->pos,plan);
            if(fresh(r,1,now)&&r->lap==r->total)return snprintf(out,cap,"Final lap. P %d. %s %s",r->pos,behind,battery);
            return snprintf(out,cap,"Lap %d, P %d. %s %s",r->lap,r->pos,*ahead?ahead:behind,tyre);
        }
        break;
    default:return 0;
    }
    return snprintf(out,cap,"Data unavailable.");
}

// 36 seconds at 10 ticks per second. Use the exact same parser as a live race.
static void put32(uint8_t *p,unsigned x){for(int j=0;j<4;j++)p[j]=(uint8_t)(x>>(j*8));}
static void putFloat(uint8_t *p,float x){uint32_t u;memcpy(&u,&x,4);put32(p,u);}
// One car on a straight. The driver is at zero, and right is towards negative x.
static void putCar(uint8_t *cars,int slot,float along,float across){
    uint8_t *a=cars+60*slot;
    putFloat(a,-across); putFloat(a+8,1000+along); putFloat(a+20,70);
    a[28]=0xff; a[29]=0x7f; a[30]=1; a[31]=0x80; // Forward +z, right -x.
}
// How far back the car behind is while it tries a move into turn one.
static float lunge(int t){
    return t<200||t>=245?-60:t<215?-14+0.8f*(t-200):t<228?-2:-2-0.8f*(t-228);
}
static unsigned lungeGap(int t){
    float back=-lunge(t);
    return back>=60?(unsigned)(1230+t):back<4?60:(unsigned)(back/70*1000);
}
int demoPacket(int t,int id,uint8_t *p,int cap){
    if(!p||t<0||t>=360||id<0||id>=PACKETS||!season25.sizes[id]||cap<season25.sizes[id])return 0;
    if(id==3&&t!=130)return 0;
    int n=season25.sizes[id];
    memset(p,0,n); p[0]=233;p[1]=7;p[2]=25;p[5]=1;p[6]=(uint8_t)id;p[7]=42;p[28]=255;
    put32(p+23,(unsigned)t);
    uint8_t *a=p+29;
    switch(id){
    case 0:putCar(a,0,0,0);putCar(a,1,lunge(t),2.6f);break;
    case 1:p[32]=15;p[33]=0x88;p[34]=0x13;p[35]=15;p[153]=t>=90&&t<160;p[682]=5;p[683]=6;p[684]=12;break;
    case 2:
        a[32]=6;a[33]=(uint8_t)(3+t/180);a[45]=2;
        put32(a,t<180?87921:87700);
        // Early demo gives the strategist a close, dry battle before the safety car.
        put32(a+14,t<90?900-5*t:2500-4*t);
        a[57+33]=a[2*57+33]=a[33];
        a[2*57+32]=5;a[2*57+45]=2;
        a[57+32]=7;a[57+45]=2;put32(a+57+14,lungeGap(t));
        if(t>=300)a[38]=5;
        break;
    case 3:memcpy(a,"SCAR",4);a[4]=a[5]=1;break;
    case 6:put32(a,110+t%170);for(int j=0;j<4;j++)a[34+j]=(uint8_t)(95+j);break;
    case 7:a[26]=17;a[27]=(uint8_t)(2+t/180);putFloat(a+37,2560000-1500*t);putFloat(a+13,0.7f);break;
    case 10:for(int j=0;j<4;j++)putFloat(a+j*4,30-j*3+t/100.f);
        if(t>=240)a[28]=18;
        break;
    case 12:{
        // A fitted medium, then a fresh medium, hard and soft.
        const uint8_t sets[4][2]={{17,12},{17,14},{18,20},{16,8}};
        for(int j=0;j<4;j++){
            uint8_t *set=p+30+10*j;
            set[1]=sets[j][0]; set[3]=1; set[5]=sets[j][1]; set[9]=j==0;
        }
        break;
    }
    case 11:p[30]=3;p[32]=1;put32(p+36,87500);p[49]=1;break;
    }
    return n;
}

int nextAlert(AlertQueue *q,const Race *r,int event,double now){
    if(q->session!=r->uid || q->player!=r->player){
        *q=(AlertQueue){.session=r->uid,.player=r->player};
    }
    if(event==CANCEL_CALL || !running(r,now) || r->pit){
        q->wingUntil=q->penaltyUntil=0;
    }
    if(event>=FULL_SC && event<=RED_FLAG){
        q->holdUntil=now+2;
        return event;
    }
    if(event==WING){
        q->wingUntil=now+7;
        q->left=r->leftWing;
        q->right=r->rightWing;
    }else if(event==TIME_PENALTY){
        q->penaltyUntil=now+7;
        q->seconds=r->penalty;
    }
    if(q->holdUntil>now || !running(r,now) || r->pit)return 0;
    if(q->wingUntil>now && fresh(r,10,now) && q->left==r->leftWing && q->right==r->rightWing){
        q->wingUntil=0;
        q->holdUntil=now+3.3;
        return WING;
    }
    if(q->penaltyUntil>now && q->seconds==r->penalty){
        q->penaltyUntil=0;
        q->holdUntil=now+2.6;
        return TIME_PENALTY;
    }
    return 0;
}

// Compressed six-lap rehearsal. Only the display clock is accelerated.
// Packet fields take the same validation and analysis path as live UDP.
int strategyPacket(int tick,int id,uint8_t *p,int cap){
    if(tick<0||tick>=580||id==3||id==11)return 0;
    int n=demoPacket(0,id,p,cap);
    if(!n)return 0;
    p[7]=83;
    put32(p+23,(unsigned)tick);
    int lap=tick<180?1+tick/60:tick<430?4:tick<490?5:6;
    // Our stop, late on lap four. The tires change halfway through it.
    int stopped=tick>=425;
    uint8_t *a=p+29;
    float progress=tick<180?tick/60.f:tick<430?3+(tick-180)/250.f:4+(tick-430)/60.f;
    // The pass for P5, down the right of the car leaving the pits.
    if(id==0){
        memset(a,0,60*22);
        putCar(a,0,0,0);
        if(tick>=475&&tick<530)putCar(a,2,0.5f*(478-tick),-2.6f);
    }else if(id==1){
        p[32]=6;p[682]=4;p[683]=5;p[684]=8;
    }else if(id==2){
        // Each car's gap to the one in front. The two cars around us stop on lap five, so
        // we lead them at the flag. Slot 0 is ours, and the others at the back stop first.
        static const struct{int until,first,slot[5];unsigned gap[5];} order[]={
            {100,5,{2,0,1,3,4},{0,1200,2000,10500,9000}},
            {395,5,{2,0,1,3,4},{0,1200,4500,10500,9000}},
            {425,5,{2,0,1,3,4},{0,1200,4500,32500,9000}},
            {465,5,{2,1,0,3,4},{0,5700,17500,15000,9000}},
            {478,5,{2,0,1,3,4},{0,1400,5300,8000,9000}},
            {580,5,{0,2,1,3,4},{6000,600,6100,8000,9000}},
        };
        static const struct{int slot,in,out;} lane[]={{1,80,100},{3,385,405},{4,385,405},{0,410,440},{1,450,475},{2,455,475}};
        int k=0;
        while(tick>=order[k].until)k++;
        for(int i=0;i<5;i++){
            uint8_t *car=a+57*order[k].slot[i];
            car[32]=(uint8_t)(order[k].first+i);car[33]=(uint8_t)lap;car[35]=0;car[45]=2;
            put32(car+14,order[k].gap[i]);
        }
        for(unsigned i=0;i<sizeof lane/sizeof *lane;i++){
            uint8_t *car=a+57*lane[i].slot;
            if(tick>=lane[i].in&&tick<lane[i].out)car[34]=1;
            if(tick>=(lane[i].in+lane[i].out)/2)car[35]++;
        }
        put32(a+57*2,90000);
        const unsigned last[]={0,0,90100,90400,90600,99200,102700};
        put32(a,last[lap]);
        if(tick>=550)a[45]=3;
    }else if(id==7){
        // Enough to finish with about 0.7 laps to spare.
        putFloat(a+5,10.72f-1.6f*progress);
        a[26]=stopped?16:17;
        a[27]=(uint8_t)(stopped?(lap>4?lap-5:0):lap-1);
        putFloat(a+37,2800000-1500*tick);
    }else if(id==10){
        for(int i=0;i<4;i++)putFloat(a+4*i,stopped?(tick-425)*(0.1f-i*0.01f):20.f-2*i+progress*(5.f-i*0.5f));
    }else if(id==12){
        // Compressed like the laps: the soft lasts two, so our plan agrees with lap four.
        const uint8_t usable[4]={12,12,20,2};
        const int delta[4]={0,-400,900,-1000};
        for(int j=0;j<4;j++){
            uint8_t *set=p+30+10*j;
            set[2]=j?0:20; set[6]=usable[j]; set[9]=j==(stopped?3:0);
            set[7]=(uint8_t)(delta[j]&255); set[8]=(uint8_t)((delta[j]>>8)&255);
        }
    }
    return n;
}

// A compressed wet race. Rain is forecast, arrives, and dries out again.
// Six seconds a lap for seventeen laps, on slicks, then intermediates, then slicks.
int rainPacket(int tick,int id,uint8_t *p,int cap){
    enum { LAP=60, LAPS=17 };
    if(tick<0||tick>=LAP*LAPS||id==0||id==3||id==11)return 0; // No car comes alongside.
    int n=demoPacket(0,id,p,cap);
    if(!n)return 0;
    p[7]=84;
    put32(p+23,(unsigned)tick);
    const int lap=1+tick/LAP, into=tick%LAP;
    // Our stops follow the calls: intermediates at the end of lap 6, slicks at the end of lap 11.
    const int stops=(tick>=6*LAP)+(tick>=11*LAP), wet=stops==1;
    const int raining=lap>=4&&lap<10;
    // Lap times in milliseconds for the lap just completed.
    const int slick[]={0,90000,90000,90000,92500,101500,0,0,0,0,0,97000,94000,92000,91000,90500,90500};
    const int inter[]={0,0,0,0,0,99500,99000,99500,99000,98500,97000,96500,96000,96000,96000,96000,96000};
    uint8_t *a=p+29;
    if(id==1){
        p[29]=raining?LIGHT_RAIN:lap<3?0:2; p[32]=LAPS; p[682]=lap<8?4:0; p[683]=lap<8?6:0; p[684]=8;
        p[155]=4;
        const int minutes[]={0,5,10,15};
        for(int i=0;i<4;i++){
            uint8_t *sample=p+156+8*i;
            // Rain between laps 4 and 10, at about 90 seconds a lap.
            const int then=lap*90+minutes[i]*60, falls=then>=4*90&&then<10*90;
            sample[0]=15; sample[1]=(uint8_t)minutes[i]; sample[2]=falls?LIGHT_RAIN:2; sample[7]=falls?80:10;
        }
    }else if(id==2){
        a[32]=6; a[33]=(uint8_t)lap; a[35]=(uint8_t)stops;
        a[34]=(tick>=6*LAP-6&&tick<6*LAP+6)||(tick>=11*LAP-6&&tick<11*LAP+6);
        put32(a,(unsigned)(wet&&lap>7?inter[lap-1]:slick[lap-1]));
        if(lap==7||lap==12)put32(a,118000);
        putFloat(a+20,5000.f*into/LAP); putFloat(a+24,5000.f*(tick/(float)LAP));
        put32(a+14,2600);
        // The second and third cars behind stop early each time.
        const int slots[]={1,3,4,5}, places[]={7,8,9,10}, gaps[]={3200,8000,9000,7000};
        for(int i=0;i<4;i++){
            uint8_t *car=a+57*slots[i];
            const int early=i>0&&i<3, change=early?4:6, back=early?10:11;
            const int on=lap>change&&lap<=back;
            car[32]=(uint8_t)places[i]; car[33]=(uint8_t)lap; car[45]=2;
            car[35]=(uint8_t)((lap>change)+(lap>back));
            car[34]=(lap==change&&into>=LAP-6)||(lap==back&&into>=LAP-6);
            put32(car,(unsigned)(lap==change+1||lap==back+1?118000:on?inter[lap-1]:slick[lap-1]));
            put32(car+14,(unsigned)gaps[i]);
            putFloat(car+24,5000.f*(tick/(float)LAP)-120.f*(i+1));
        }
        uint8_t *front=a+57*2;
        front[33]=(uint8_t)lap;
        put32(front,a[0]|(unsigned)a[1]<<8|(unsigned)a[2]<<16);
        if(tick>=LAP*LAPS-10)a[45]=3;
    }else if(id==7){
        for(int i=0;i<6;i++){
            uint8_t *car=a+55*i;
            const int early=i==3||i==4;
            const int on=i==0?wet:lap>(early?4:6)&&lap<=(early?10:11);
            car[26]=on?7:17;
            car[27]=(uint8_t)(i==0?(stops==0?lap:stops==1?lap-6:lap-11):lap);
        }
        putFloat(a+37,2900000-600*tick);
    }else if(id==10){
        const float worn=stops==0?12+tick*0.05f:stops==1?4+(tick-6*LAP)*0.05f:2+(tick-11*LAP)*0.05f;
        for(int i=0;i<4;i++)putFloat(a+4*i,worn-0.5f*i);
    }else if(id==12){
        const uint8_t sets[6][2]={{17,14},{17,14},{18,20},{16,8},{7,15},{8,15}};
        for(int j=0;j<6;j++){
            uint8_t *set=p+30+10*j;
            set[1]=sets[j][0]; set[3]=1; set[5]=sets[j][1]; set[9]=stops==0?j==0:stops==1?j==4:j==3;
        }
    }
    return n;
}
