"""Run with no console sender active. Exercises localhost UDP on port 20777."""
import socket
import subprocess
import tempfile
from pathlib import Path
import time
import replay

root = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as folder:
    exe = Path(folder)/'receiver'
    subprocess.run(['cc','-std=c17','-Wall','-Wextra','-Werror','Race.c','receiver.c','-o',exe],
                   cwd=root,check=True)
    proc = subprocess.Popen([exe,'--mute'],stdout=subprocess.PIPE,stdin=subprocess.DEVNULL,text=True)
    try:
        assert 'APEX' in proc.stdout.readline()
        with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sender:
            for i in range(2):
                for ms,p in replay.demo(2025+i):
                    if p[6] in (1,2,10) and ms%500==0:
                        sender.sendto(p,('127.0.0.1',20777))
                        time.sleep(.003)
                time.sleep(3.5 if i==0 else .15)
    finally:
        proc.terminate()
        out = proc.communicate(timeout=4)[0]
    assert proc.returncode==0
    assert out.count('Connected to')==2 and out.count('Signal lost')==1,out
    assert out.count('RADIO  Lap 2')==2 and out.count('RADIO  Lap 3')==2,out
    print('Local UDP passed. A 2025 then a 2026 session, one timeout, four lap calls.')
