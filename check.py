"""Offline tests for the decoder and the demo recording format."""
import ctypes as c
from pathlib import Path
import struct
import subprocess
import tempfile
import replay

root = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as path:
    tmp = Path(path)
    compiler = ['cc','-std=c17','-Wall','-Wextra','-Werror','Race.c']
    for test in ('test','scenario','regression','stress','format26'):
        subprocess.run(compiler+[test+'.c','-o',tmp/test],cwd=root,check=True)
        subprocess.run([tmp/test],check=True)
    subprocess.run(compiler+['-shared','-fPIC','-o',tmp/'decoder.so'],cwd=root,check=True)
    lib = c.CDLL(str(tmp/'decoder.so'))
    lib.feed.argtypes = [c.c_void_p,c.c_char_p,c.c_int,c.c_double]
    recording = tmp/'race.bin'
    for season in (2025,2026):
        state = c.create_string_buffer(4096)
        with recording.open('wb') as out:
            for ms,packet in replay.demo(season):
                out.write(struct.pack('<IH',ms,len(packet))+packet)
        calls = []
        for ms,packet in replay.replay(recording):
            result = lib.feed(state,bytes(packet),len(packet),10+ms/1000)
            assert result>0
            if result==2:
                calls.append(ms)
        assert calls==[6000,12000],calls
        print(f'{season} replay passed. Lap events at 6 and 12 seconds.')
