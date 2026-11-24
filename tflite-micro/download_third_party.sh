# Need to download flatbuffer, gemmlowp and ruy
TFLM_ROOT=$PWD/
cd tensorflow/lite/micro/tools/make
# make on this machine is linked to 3.8. Use gmake
gmake third_party_downloads TENSORFLOW_ROOT=${TFLM_ROOT}
