"""Compare actual RTL-GAO samples against independent FIR convolution and FFT."""
import argparse
import csv
import json
from pathlib import Path
import sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from model import COEFFICIENTS
sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_tones import tone_sample

N = 512
FS = 27_000_000
PERIOD = 64

def signed(value, width):
    if not 0 <= value < 1<<width:
        raise ValueError(f"Value {value} outside unsigned {width}-bit range")
    return value - (1<<width) if value & (1<<(width-1)) else value

def read_gao(path, radix):
    with path.open(newline="", encoding="utf-8-sig") as file:
        rows = csv.reader(file, skipinitialspace=True)
        for row in rows:
            if row and row[0].strip().lower()=="data:":
                break
        else:
            raise ValueError("No GAO Data: section found")
        names = [s.strip() for s in next(rows)]
        # Grouped buses are exported as full bus names (possibly with ranges).
        def col(name):
            matches = [i for i,v in enumerate(names)
                       if v == name or v.startswith(name+"[")]
            if len(matches)!=1:
                raise ValueError(f"Expected one grouped signal {name}, found {matches}; headers: {names}")
            return matches[0]
        ids = {key:col(key) for key in [
            "aligned_index","aligned_input","result","valid_out","capture_start","rst"]}
        def item(row,key):
            return int(row[ids[key]].strip(),radix)
        data=[]
        for row in rows:
            if not row or not row[0].strip(): continue
            data.append((item(row,"aligned_index"),signed(item(row,"aligned_input"),8),
                         signed(item(row,"result"),24),item(row,"valid_out"),
                         item(row,"capture_start"),item(row,"rst")))
    return data

def analyze(data, out_dir, sample_rate):
    start=next((i for i,(_,_,_,valid,trig,rst) in enumerate(data)
                if valid==1 and trig==1 and rst==0),None)
    if start is None: raise ValueError("No active capture_start pulse found")
    selected=data[start:start+N]
    if len(selected)!=N: raise ValueError("Capture does not contain 512 samples after trigger")
    idx,x,y,valid,trig,rst=map(np.array,zip(*selected))
    if np.any(valid!=1) or np.any(rst!=0):
        raise ValueError("Capture includes reset or invalid output")
    if idx[0]!=64 or np.any(idx!=(64+np.arange(N))%1024):
        raise ValueError("Output indices are not consecutive from trigger index 64")
    x_ref=np.array([tone_sample(int(i)%PERIOD) for i in idx])
    expected=np.array([sum(c*tone_sample((int(i)-k)%PERIOD)
                           for k,c in enumerate(COEFFICIENTS)) for i in idx])
    if not np.array_equal(x,x_ref):
        raise ValueError("Captured input differs from generated two-tone vector")
    matches=int(np.sum(y==expected))
    if matches!=N:
        i=int(np.where(y!=expected)[0][0])
        raise ValueError(f"Only {matches}/{N} outputs match; first mismatch at index {idx[i]}: {y[i]} != {expected[i]}")
    scaled=y/128.0
    spec_x=2*np.abs(np.fft.rfft(x))/N
    spec_y=2*np.abs(np.fft.rfft(scaled))/N
    low,high=8,200
    gains=20*np.log10(spec_y[[low,high]]/spec_x[[low,high]])
    frequencies=np.fft.rfftfreq(N,d=1/sample_rate)
    summary={"samples_verified":matches,"sample_rate_hz":sample_rate,
             "low_tone_hz":float(frequencies[low]),"high_tone_hz":float(frequencies[high]),
             "low_tone_gain_db":float(gains[0]),"high_tone_gain_db":float(gains[1]),
             "relative_noise_reduction_db":float(gains[0]-gains[1])}
    out_dir.mkdir(parents=True, exist_ok=True)
    with (out_dir/"comparison.csv").open("w",newline="") as f:
        w=csv.writer(f); w.writerow(["sample_index","input","fpga_raw","reference_raw","fpga_scaled"])
        w.writerows(zip(idx,x,y,expected,scaled))
    with (out_dir/"summary.json").open("w") as f: json.dump(summary,f,indent=2)
    fig,ax=plt.subplots(2,1,figsize=(10,6),sharex=True,layout="constrained")
    t=np.arange(128)*1e6/sample_rate
    ax[0].plot(t,x[:128],color="#c76a24",label="Captured noisy input")
    ax[1].plot(t,scaled[:128],color="#168653",label="Captured FPGA output")
    for a in ax:
        a.set_ylabel("Sample amplitude"); a.grid(alpha=.25); a.legend()
    ax[0].set_title("Two-tone FIR capture (first 128 verified samples)")
    ax[1].set_xlabel("Time from capture trigger (microseconds)")
    fig.savefig(out_dir/"waveforms.png",dpi=170); plt.close(fig)
    fig,ax=plt.subplots(figsize=(10,5),layout="constrained")
    ax.plot(frequencies/1e6,20*np.log10(np.maximum(spec_x,1e-10)),label="Input")
    ax.plot(frequencies/1e6,20*np.log10(np.maximum(spec_y,1e-10)),label="Output")
    ax.scatter(frequencies[[low,high]]/1e6,20*np.log10(spec_y[[low,high]]),color="#168653",zorder=3)
    ax.set(xlabel="Frequency (MHz)",ylabel="Amplitude (dB relative to 1 sample unit)",
           title="512-point FFT of captured FPGA input and output",ylim=(-70,45))
    ax.grid(alpha=.25); ax.legend()
    fig.savefig(out_dir/"spectrum.png",dpi=170); plt.close(fig)
    print("PASS: 512/512 bit-exact FIR results")
    print(json.dumps(summary,indent=2))
    return summary

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("capture",type=Path)
    p.add_argument("--out-dir",type=Path,default=Path("demo_results"))
    p.add_argument("--sample-rate",type=float,default=FS)
    p.add_argument("--radix",choices=["hex","dec","bin"],default="hex")
    a=p.parse_args()
    if a.sample_rate<=0: p.error("sample rate must be positive")
    analyze(read_gao(a.capture,{"hex":16,"dec":10,"bin":2}[a.radix]),a.out_dir,a.sample_rate)

if __name__=="__main__":
    main()
