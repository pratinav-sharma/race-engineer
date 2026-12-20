"""python3 replay.py PHONE_IP [race.bin]"""
import time, struct, socket, sys, ipaddress
def demo():
    for f in range(320):
        for kind,size in [(1,753),(6,1352),(10,1041),(2,1285)]:
            if kind in [1,10] and f%10: continue
            b=bytearray(size)
            struct.pack_into('<H',b,0,2025)
            b[5]=1
            b[6]=kind
            struct.pack_into('<Q',b,7,789)
            struct.pack_into('<I',b,23,f)
            if kind==1:
                b[32]=10
                b[35]=15
                b[682:685]=bytes([3,4,12])
            if kind==2:
                b[61:63]=bytes([6,1+f//120])
                b[74]=2
                if f>=120: struct.pack_into('<I',b,29,87700)
                struct.pack_into('<H',b,43,1450)
            if kind==6: struct.pack_into('<H',b,29,100+f%160)
            if kind==10: struct.pack_into('<ffff',b,29,32,30,42,38)
            yield f*50,b
def replay(path):
    with open(path,'rb') as fh:
        while header:=fh.read(6):
            ms,length=struct.unpack('<IH',header)
            if length not in (753,1352,1041,1285,1239,45,1460): raise ValueError('Unexpected packet length')
            packet=fh.read(length)
            if len(packet)!=length: raise ValueError('Truncated packet')
            yield ms,packet
if __name__=='__main__':
    host=ipaddress.IPv4Address(sys.argv[1])
    if not host.is_private or host.is_multicast: sys.exit('Use a private LAN address')
    stream=replay(sys.argv[2]) if len(sys.argv)>2 else demo()
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
        start=time.monotonic()
        for ms,b in stream:
            time.sleep(max(0,start+ms/1000-time.monotonic()))
            sock.sendto(b,(str(host),20777))
