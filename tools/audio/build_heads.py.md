# build_heads.py

Makes the head table of the 3D audio, `packages/audio/nlaudio/data_static/nlaudio/heads.dat`, from the recordings of the
[SADIE II database](https://www.york.ac.uk/sadie-project/database.html) (University of York, Apache-2.0,
[version 2-2](https://zenodo.org/records/12092466)). Needs numpy and scipy.

```powershell
python tools\audio\build_heads.py --from <folder with the zips> --out out\audio\heads.dat "KU 100=D1" "KEMAR=D2" "Small=H15"
python tools\inputs.py import audio --file out\audio\heads.dat=nlaudio/data_static/nlaudio/heads.dat
```

Each zip is checked against the SHA-256 in the script. For each head: the 44.1 kHz responses; the time between the ears from the match with their own minimum phase below 6 kHz;
flat below 250 Hz; divided by the mean of all directions; blended onto the 1,442 directions of `audio/native/heads.cpp`; minimum phase, 96 samples, 16 bits.
Prints, and with `--report` writes, for each head the number of recorded directions, the longest time between the ears, the mean power (about 1) and the level difference at the side.
Exit 0; 1 and a message for a wrong file.
