#!/bin/sh
# claude-notify — regenerate the bundled chimes on macOS/Linux (POSIX sh + awk).
#
# Produces the exact same ORIGINAL, public-domain (CC0) 16-bit PCM WAV chimes as
# tools/generate_sounds.ps1. The sounds ship with the plugin already, so you only
# need this if you want to rebuild or tweak them. Requires only sh + awk.
#
# Usage: sh tools/generate_sounds.sh [output_dir]

OUT=${1:-"$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)/sounds"}

# gen <relative/path.wav> <total_seconds> "onset,freq,dur,amp,attack,tau; ..."
gen() {
    _path="$OUT/$1"; _total=$2; _spec=$3
    mkdir -p "$(dirname -- "$_path")"
    # LC_ALL=C is REQUIRED so awk's printf "%c" emits single raw bytes (0-255)
    # instead of multi-byte UTF-8 for values >127 (which would corrupt the PCM).
    LC_ALL=C awk -v spec="$_spec" -v total="$_total" 'BEGIN{
        SR=44100; PI=atan2(0,-1); peak=0.72;
        # parse partials
        n=split(spec, parts, ";"); maxend=0;
        np=0;
        for(i=1;i<=n;i++){
            if(parts[i] ~ /^[[:space:]]*$/) continue;
            m=split(parts[i], f, ",");
            np++; on[np]=f[1]+0; fr[np]=f[2]+0; du[np]=f[3]+0; am[np]=f[4]+0; at[np]=f[5]+0; ta[np]=f[6]+0;
            e=on[np]+du[np]; if(e>maxend) maxend=e;
        }
        dur = (total+0 > maxend) ? total+0 : maxend;
        N=int(SR*dur);
        # synthesize
        mx=0;
        for(s=0;s<N;s++){ buf[s]=0 }
        for(p=1;p<=np;p++){
            start=int(on[p]*SR); len=int(du[p]*SR); w=2*PI*fr[p];
            for(i=0;i<len;i++){
                idx=start+i; if(idx<0||idx>=N) continue;
                t=i/SR;
                if(t<at[p]) env=t/at[p]; else env=exp(-(t-at[p])/ta[p]);
                buf[idx]+=am[p]*env*sin(w*t);
            }
        }
        for(s=0;s<N;s++){ a=buf[s]; if(a<0)a=-a; if(a>mx)mx=a; }
        scale=(mx>0)?(peak*32767.0/mx):0;
        data=N*2;
        # ---- write WAV to stdout ----
        emitStr("RIFF"); emitU32(36+data); emitStr("WAVE");
        emitStr("fmt "); emitU32(16); emitU16(1); emitU16(1);
        emitU32(SR); emitU32(SR*2); emitU16(2); emitU16(16);
        emitStr("data"); emitU32(data);
        for(s=0;s<N;s++){
            v=int(buf[s]*scale + (buf[s]>=0?0.5:-0.5));
            if(v>32767)v=32767; if(v<-32768)v=-32768;
            if(v<0)v+=65536;
            printf "%c%c", v%256, int(v/256);
        }
    }
    function emitStr(x,   k){ for(k=1;k<=length(x);k++) printf "%c", substr(x,k,1); }
    function emitU32(x){ printf "%c%c%c%c", x%256, int(x/256)%256, int(x/65536)%256, int(x/16777216)%256; }
    function emitU16(x){ printf "%c%c", x%256, int(x/256)%256; }
    ' > "$_path"
    printf '  wrote %s\n' "$_path"
}

printf 'Generating claude-notify chimes into %s\n' "$OUT"

gen 'default.wav'                0.65 '0,523.25,0.65,0.9,0.006,0.28; 0,659.25,0.65,0.7,0.006,0.28; 0,783.99,0.65,0.7,0.006,0.28'
gen 'complete/success.wav'       0.8  '0,523.25,0.7,0.9,0.005,0.30; 0.09,659.25,0.6,0.9,0.005,0.30; 0.18,783.99,0.5,0.9,0.005,0.30; 0.27,1046.5,0.5,1.0,0.005,0.35'
gen 'complete/victory.wav'       1.0  '0,523.25,0.5,0.8,0.005,0.22; 0,659.25,0.5,0.7,0.005,0.22; 0,783.99,0.5,0.7,0.005,0.22; 0.2,1046.5,0.8,0.9,0.005,0.40; 0.2,1318.51,0.8,0.7,0.005,0.40; 0.2,1567.98,0.8,0.6,0.005,0.40'
gen 'complete/chill.wav'         1.3  '0,261.63,1.3,0.8,0.05,0.65; 0,329.63,1.3,0.6,0.06,0.65; 0,392.0,1.3,0.6,0.07,0.65; 0,493.88,1.3,0.5,0.08,0.65'
gen 'attention/attention.wav'    0.55 '0,1318.51,0.35,0.85,0.005,0.16; 0.14,1567.98,0.40,0.90,0.005,0.18'
gen 'attention/notification.wav' 0.55 '0,880.0,0.55,0.9,0.005,0.22; 0,1760.0,0.55,0.25,0.005,0.14'
gen 'attention/alert.wav'        0.5  '0,880.0,0.10,0.9,0.004,0.05; 0.13,880.0,0.10,0.9,0.004,0.05; 0.26,880.0,0.12,0.9,0.004,0.06'
gen 'error/error.wav'            0.65 '0,783.99,0.35,0.85,0.005,0.16; 0.16,587.33,0.45,0.90,0.005,0.22'

printf 'Done.\n'
