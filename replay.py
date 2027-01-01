"""python3 replay.py PHONE_IP [race.bin | --2026 | --wheel]"""
import time, struct, socket, sys, ipaddress
# Car records keep their offsets for slot 0, so only the packet sizes change by season.
SIZES={2025:{0:1349,1:753,2:1285,3:45,6:1352,7:1239,10:1041,11:1460,12:231,13:273,14:101},
       2026:{0:1325,1:926,2:1399,3:45,6:1448,7:1445,10:1133,11:1460,12:231,13:273,14:104,16:269}}
LENGTHS={n for sizes in SIZES.values() for n in sizes.values()}
def demo(season=2025,wheel=False,uid=789):
    for f in range(320):
        # A tap of UDP Action 1 every five seconds, held for a fifth of a second.
        if wheel and f>=60 and f%100 in (60,64):
            b=bytearray(45)
            struct.pack_into('<H',b,0,season)
            b[5:7]=bytes([1,3])
            struct.pack_into('<Q',b,7,uid)
            struct.pack_into('<I',b,23,f)
            b[29:33]=b'BUTN'
            struct.pack_into('<I',b,33,0x00100000 if f%100==60 else 0)
            yield f*50,b
        for kind in [1,6,10,2]+([16] if season==2026 else []):
            if kind in [1,10] and f%10: continue
            b=bytearray(SIZES[season][kind])
            struct.pack_into('<H',b,0,season)
            b[5]=1
            b[6]=kind
            struct.pack_into('<Q',b,7,uid)
            struct.pack_into('<I',b,23,f)
            if kind==1:
                b[32]=10
                b[35]=15
                if season==2026: b[37]=13
                b[682:685]=bytes([3,4,12])
            if kind==2:
                b[61:63]=bytes([6,1+f//120])
                b[74]=2
                if f>=120: struct.pack_into('<I',b,29,87700)
                struct.pack_into('<H',b,43,1450)
            if kind==6: struct.pack_into('<H',b,29,100+f%160)
            if kind==10: struct.pack_into('<ffff',b,29,32,30,42,38)
            if kind==16: b[29:39]=bytes([f%80<40,1,0,0,f%120<60,0,0,0,1,0])
            yield f*50,b
def replay(path):
    with open(path,'rb') as fh:
        while header:=fh.read(6):
            ms,length=struct.unpack('<IH',header)
            if length not in LENGTHS: raise ValueError('Unexpected packet length')
            packet=fh.read(length)
            if len(packet)!=length: raise ValueError('Truncated packet')
            yield ms,packet
if __name__=='__main__':
    host=ipaddress.IPv4Address(sys.argv[1])
    if not host.is_private or host.is_multicast: sys.exit('Use a private LAN address')
    source=sys.argv[2] if len(sys.argv)>2 else None
    stream=demo(2026) if source=='--2026' else demo(wheel=True,uid=int(time.time())) if source=='--wheel' else replay(source) if source else demo()
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
        start=time.monotonic()
        for ms,b in stream:
            time.sleep(max(0,start+ms/1000-time.monotonic()))
            sock.sendto(b,(str(host),20777))
