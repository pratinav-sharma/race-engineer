// Standalone fallback for a Mac with Command Line Tools. No Python or signing.
#define _DEFAULT_SOURCE
#define _DARWIN_C_SOURCE
#include "Race.h"
#include <arpa/inet.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
extern char **environ;
static pid_t speaking;
static int muted;
static volatile sig_atomic_t done;
static void quit(int sig){(void)sig;done=1;}
static double clockNow(void){
    struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);
    return t.tv_sec+t.tv_nsec/1e9;
}
static void quiet(void){
    if(speaking>0){
        if(waitpid(speaking,NULL,WNOHANG)==0){
            kill(speaking,SIGTERM);
            while(waitpid(speaking,NULL,0)<0&&errno==EINTR){}
        }
        speaking=0;
    }
}
static void speak(const Race *r,int code){
    char line[256];
    if(!radioLine(r,code,clockNow(),line,sizeof line))return;
    printf("\nRADIO  %s\n",line);
    if(muted||access("/usr/bin/say",X_OK))return;
    if(code==LAP_CALL&&speaking>0&&waitpid(speaking,NULL,WNOHANG)==0)return;
    quiet();
    char *argv[]={"say",line,NULL};
    if(posix_spawn(&speaking,"/usr/bin/say",NULL,NULL,argv,environ))speaking=0;
}
static void addresses(void){
    struct ifaddrs *head=NULL;
    if(getifaddrs(&head))return;
    for(struct ifaddrs *i=head;i;i=i->ifa_next){
        if(!i->ifa_addr||i->ifa_addr->sa_family!=AF_INET||
           (i->ifa_flags&IFF_LOOPBACK)||!(i->ifa_flags&IFF_UP))continue;
        struct sockaddr_in *a=(struct sockaddr_in *)i->ifa_addr;
        printf("  %s  %s\n",i->ifa_name,inet_ntoa(a->sin_addr));
    }
    freeifaddrs(head);
}
int main(int argc,char **argv){
    muted=argc>1&&!strcmp(argv[1],"--mute");
    int fd=socket(AF_INET,SOCK_DGRAM,0);
    struct sockaddr_in addr={0};
    addr.sin_family=AF_INET;addr.sin_port=htons(20777);
    if(fd<0||bind(fd,(struct sockaddr *)&addr,sizeof addr)){perror("UDP port 20777");return 1;}
    setvbuf(stdout,NULL,_IONBF,0);
    signal(SIGINT,quit);signal(SIGTERM,quit);
    puts("APEX   |   UDP 20777   |   Use the LAN address on the PS5 network");
    addresses();
    puts("Type a key and press Return: g gaps, t tires, p plan, e ERS, l lap, w wing, s status, o overtake, q quit");
    int input=isatty(STDIN_FILENO);
    double last=0,printed=0;
    AlertQueue alerts={0};
    in_addr_t source=0;
    Race race={0};
    while(!done){
        fd_set reads;FD_ZERO(&reads);FD_SET(fd,&reads);
        if(input)FD_SET(STDIN_FILENO,&reads);
        struct timeval tv={0,200000};
        if(select(fd+1,&reads,NULL,NULL,&tv)<0){
            if(errno==EINTR)continue;
            perror("select");break;
        }
        double now=clockNow();
        if(last&&now-last>=3){
            puts("\nSignal lost. Listening for telemetry.");
            quiet();last=0;source=0;race=(Race){0};alerts=(AlertQueue){0};
        }
        if(input&&FD_ISSET(STDIN_FILENO,&reads)){
            char buf[64];
            if(!fgets(buf,sizeof buf,stdin))input=0;
            else if(buf[0]=='q')break;
            else{
                const char *keys="gtpelwso";
                const char *key=strchr(keys,buf[0]);
                if(key)speak(&race,REQUEST_GAPS+(int)(key-keys));
            }
        }
        if(!FD_ISSET(fd,&reads)){
            int pending=nextAlert(&alerts,&race,0,now);
            if(pending)speak(&race,pending);
            continue;
        }
        uint8_t data[2048];struct sockaddr_in from={0};socklen_t len=sizeof from;
        ssize_t n=recvfrom(fd,data,sizeof data,0,(struct sockaddr *)&from,&len);
        if(n<=0||(source&&source!=from.sin_addr.s_addr))continue;
        int event=feed(&race,data,(int)n,now);
        if(event<0&&now-printed>1){puts("Check UDP format. Choose 2025 or 2026.");printed=now;}
        if(event<=0)continue;
        if(!last)printf("Connected to %s\n",inet_ntoa(from.sin_addr));
        last=now;source=from.sin_addr.s_addr;
        if(event==CANCEL_CALL)quiet();
        int ready=nextAlert(&alerts,&race,event,now);
        if(ready)speak(&race,ready);
        if(event==LAP_CALL && now>=alerts.holdUntil)speak(&race,event);
        if(now-printed>=0.5){
            printed=now;
            printf("\r%-85s\r","");
            if(fresh(&race,2,now))printf("L%d P%d   ",race.lap,race.pos);
            if(fresh(&race,6,now))printf("%d km/h   ",race.speed);
            if(fresh(&race,7,now))printf("ERS %.2f MJ   ",race.energy/1e6);
            if(fresh(&race,10,now))printf("Wear FL %d FR %d RL %d RR %d   ",
                race.tyres[2],race.tyres[3],race.tyres[0],race.tyres[1]);
            if(windowOK(&race,now))printf("Plan L%d",race.ideal);
        }
    }
    quiet();close(fd);puts("\nStopped.");return 0;
}
