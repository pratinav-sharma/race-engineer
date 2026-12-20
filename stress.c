#include "Race.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

// Repeatable variation of valid demo packets. Check state and output bounds.
static uint32_t seed=4321;
static uint32_t draw(void){
    seed=seed*1664525u+1013904223u;
    return seed;
}
int main(void){
    Race r={0};
    AlertQueue alerts={0};
    uint8_t p[1460];
    const int ids[]={1,2,3,6,7,10,11};
    for(int i=0;i<100000;i++){
        int id=ids[draw()%7];
        int n=demoPacket(id==3?130:(int)(draw()%360),id,p,sizeof p);
        assert(n>0);
        for(int j=0;j<4;j++)p[23+j]=(uint8_t)((unsigned)i>>(8*j));
        for(int j=0;j<6;j++){
            int k=(int)(draw()%(unsigned)n);
            p[k]=(uint8_t)(draw()>>24);
        }
        if(i%11==0)n=(int)(draw()%(unsigned)n);
        double t=10+i*0.0125;
        unsigned char snapshot[sizeof r];
        memcpy(snapshot,&r,sizeof r);
        int event=feed(&r,p,n,t);
        if(event<=0)assert(!memcmp(snapshot,&r,sizeof r));
        assert(r.wheel>=0&&r.wheel<4&&r.wear>=0&&r.wear<=100);
        int code=nextAlert(&alerts,&r,event,t);
        if(!code)code=20+(int)(draw()%7);
        char buf[257];
        memset(buf,'X',sizeof buf);
        int cap=1+(int)(draw()%256);
        radioLine(&r,code,t,buf,cap);
        assert(buf[cap]=='X'&&memchr(buf,0,(size_t)cap));
    }
    puts("100,000 packet variations passed.");
}
