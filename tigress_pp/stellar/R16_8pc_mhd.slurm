#!/bin/bash
#SBATCH --job-name=R16-mhd # create a short name for your job
#SBATCH --account=eost        # account (mandatory for tiger3)
#SBATCH -N 6                  # node count
#SBATCH -n 512                # node count
##SBATCH -N 11                  # node count
##SBATCH -n 1024                # node count
##SBATCH --time=00:30:00       # total run time limit (HH:MM:SS)
#SBATCH --time=48:00:00       # total run time limit (HH:MM:SS)
#SBATCH --exclusive           # run on exclusive nodes 
#SBATCH --mail-type=all       # send email on job start, end and fail
#SBATCH --mail-user=ronanhix@princeton.edu
#SBATCH --output=logs/tigress-%j.out
#SBATCH --error=logs/tigress-%j.err

# check if the second argument is provided
usage="Usage: $0 <compiler> <start_flag> <MHDBC=diode> <beta=1> <fgas=0.7>"
if [ -z "$1" ]; then
    echo $usage
    exit 1
fi

CC=$1
debug_option=""
if [[ "$CC" == "icpx" || "$CC" == "icpx-b" ]]  ; then
    module purge; module load anaconda3/2023.3 intel-oneapi/2024.2 openmpi/oneapi-2024.2/4.1.6 hdf5/oneapi-2024.2/openmpi-4.1.6/1.14.4 fftw/oneapi-2024.2/3.3.10
elif [[ "$CC" == "g++" || "$CC" == "g++-b" ]] ; then
    module purge; module load anaconda3/2023.3 fftw/gcc/3.3.10 intel-mpi/gcc/2021.13 hdf5/gcc/intel-mpi/1.14.4
else
    module purge; module load anaconda3/2023.3 fftw/gcc/3.3.10 intel-mpi/gcc/2021.13 hdf5/gcc/intel-mpi/1.14.4
    CC=g++
    debug_option="-debug"
fi

# check if the second argument is provided
if [ -z "$2" ]; then
    echo $usage
    exit 1
fi

STARTFLAG=$2


# check if the third argument is provided
if [ -z "$3" ]; then
    echo $usage
    MHDBC=diode
else
    MHDBC=$3
fi

# check if the third argument is a valid value
if [[ "$MHDBC" != "diode" && "$MHDBC" != "lngrad" && "$MHDBC" != "lngrad_out" && "$MHDBC" != "lingrad" && "$MHDBC" != "lingrad_out" ]]; then
    echo "Invalid value for MHDBC=$MHDBC"
    exit 1
fi

# check if the fourth argument is provided
if [ -z "$4" ]; then
    echo $usage
    beta=10
else
    beta=$4
fi

# check if the fifth argument is provided
if [ -z "$5" ]; then
    echo $usage
    fgas=0.90
else
    fgas=$5
fi

echo "submitting a job: $0 $1 $2 $MHDBC $beta $fgas"

# Define problem and paths
physics=mhd_duale
prob=tigress_classic
PID=TIGRESS
SRCDIR=$HOME/tigris
#SCRIPTDIR=$HOME/tigris_scripts/$prob/stellar
SCRIPTDIR=$HOME/tigris_scripts/tigress_pp/stellar
SCRIPT=R16_8pc_${physics}.slurm

# Define executable and input files
EXE=tigris_mhd_duale.exe
INPUT=athinput.mhd_rst
r_return=200
t_return=2.5
RUNDIR=/scratch/gpfs/$USER/$prob/8kpc_R16_${physics}-8pc-b$beta-mhdbc_$MHDBC-fgas_$fgas-r200-$CC

# Define table directories and files
TBLDIR="$SRCDIR/inputs/tables"
COOL_TBL="tigress_coolftn.txt"
POPSYNTH_TBL="Z014_GenevaV00.txt"

lowres_bigbox="mesh/nx1=128 mesh/nx2=128 mesh/nx3=768 mesh/x1min=-1024 mesh/x1max=1024 mesh/x2min=-1024 mesh/x2max=1024 mesh/x3min=-6144 mesh/x3max=6144"
lowres_tallbox="mesh/nx3=1024 mesh/x3min=-8192 mesh/x3max=8192 meshblock/nx1=16 meshblock/nx2=16"
lowres_normal="meshblock/nx1=16 meshblock/nx2=16 meshblock/nx3=16 mesh/nx3=512 mesh/x3min=-4096 mesh/x3max=4096"
medres_normal="mesh/nx1=128 mesh/nx2=128 mesh/nx3=1024 mesh/x3min=-4096 mesh/x3max=4096"
medres_large="mesh/nx1=256 mesh/nx2=256 mesh/nx3=1024 mesh/x1min=-1024 mesh/x1max=1024 mesh/x2min=-1024 mesh/x2max=1024 mesh/x3min=-4096 mesh/x3max=4096 meshblock/nx1=64 meshblock/nx2=64"
medres_largetall="mesh/nx1=256 mesh/nx2=256 mesh/nx3=2048 mesh/x1min=-1024 mesh/x1max=1024 mesh/x2min=-1024 mesh/x2max=1024 mesh/x3min=-8192 mesh/x3max=8192 meshblock/nx1=64 meshblock/nx2=64 meshblock/nx3=32"

params="job/problem_id=$PID time/tlim=1500 $medres_largetall cooling/coolftn_file=$COOL_TBL feedback/pop_synth_file=$POPSYNTH_TBL hydro/dfloor=1.e-6 hydro/pfloor=1.e-6"
shear_periodic="mesh/ix1_bc=shear_periodic mesh/ox1_bc=shear_periodic " #hydro/fofc_shear=true"
extra_params="perturbation/rseed=1 particle1/fgas=$fgas particle1/r_return=$r_return particle1/t_return=$t_return gravity/solve_grav_hyperbolic_dt=false mesh/mhd_outflow_bc=$MHDBC problem/beta0=$beta feedback/fbinary=0.7 output2/dt=10 output3/dt=10 $shear_periodic"

R16_params="orbital_advection/Omega0=0.015 problem/Sigma_gas=5 problem/Sigma_star=5 problem/Sigma_SFR0=1e-4 problem/rho_dm=0.002 problem/z_star=500 problem/R0=16"

# Print the run directory
echo $RUNDIR

# Create run directory if it doesn't exist, or clean it if it does
if [ -d $RUNDIR ] ; then
    echo "directory exists"
    if [[ $STARTFLAG != "-r" ]]; then
        echo "cleaning up"
        rm -rf $RUNDIR/*
    fi
else
    mkdir -p $RUNDIR
fi

# Change to the run directory
cd $RUNDIR

# Print the parameters
echo $params $extra_params

# Enable pipefail option for better error handling
set -o pipefail

# Copy in Restart file for init
RST_ORIGIN=/scratch/gpfs/$USER/$prob/8kpc_R16_mhd_duale-16pc-b$beta-mhdbc_$MHDBC-fgas_$fgas-$CC
#INIT_RST=TIGRESS.00021.rst
INIT_RST=512_8pc_TIGRESS.00021.rst
echo $RST_ORIGIN

# Define the restart input file
RSTINPUT=$PID.final.rst
if [ ! -f $RSTINPUT ]; then
    echo "Starting fresh"
    cp $0 ./$SCRIPT
    cp ${SCRIPTDIR}/$EXE .
    cp $RST_ORIGIN/$INIT_RST .
    cp ${SCRIPTDIR}/../$INPUT .
    cp $TBLDIR/$COOL_TBL .
    cp $TBLDIR/$POPSYNTH_TBL .
    srun $EXE -r $INIT_RST -t 47:30:00 1> "$RUNDIR/out.txt" 2> "$RUNDIR/err.txt"
    #srun $EXE -r $INIT_RST -i $INPUT -t 47:30:00 $R16_params $params $extra_params 1> "$RUNDIR/out.txt" 2> "$RUNDIR/err.txt"
    #srun $EXE -r $INIT_RST -t 47:30:00 "restart/strict_restart=0" $params $extra_params $R16_params 1> "$RUNDIR/out.txt" 2> "$RUNDIR/err.txt"
else
    echo "Restarting"
    cp $0 ./$SCRIPT
    rstnum=`ls out.*.txt | wc -l`
    srun $EXE -r $RSTINPUT -t 47:30:00 1> "$RUNDIR/out.r${rstnum}.txt" 2> "$RUNDIR/err.r${rstnum}.txt"
fi

EXITCODE=$?
echo "EXITCODE = $EXITCODE"

set +o pipefail

#if [[ $EXITCODE -eq 2 ]]; then
#    echo "Resubmitting"
#    sbatch $SCRIPT $CC -r $MHDBC $beta $fgas
#fi

cd $RUNDIR
module purge; module load anaconda3/2020.11; module load intel/2021.1.2; module load intel-mpi/intel/2021.1.1;module load hdf5/intel-2021.1/intel-mpi/1.10.6
conda activate pyath

PYTHONDIR=$HOME/analysis/tigris_analysis/pyathena
export PYTHONPATH="$PYTHONDIR:$PYTHONPATH"
pythonscript=$PYTHONDIR/pyathena/tigresspp/plot_slices.py
echo $pythonscript

rm $RUNDIR/allslc.y/*
rm $RUNDIR/allslc.z/*
rm $RUNDIR/prj.y/*
rm $RUNDIR/prj.z/*
srun python -m mpi4py $pythonscript `pwd`
