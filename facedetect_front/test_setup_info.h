/* Input data and the INPUT_NUM macro for printing info */
#include "inputs/input_0.h"
#define INPUT_NUM 0

/* To find the variable name in model_data.hh: */
#define TFLITE_MODEL_NAME blazeface_front_128_int8_tflite

/* Size of OP_RESOLVER. Same number as the lines in SETUP_OP_RESOLVER. */
#define OP_RESOLVER_SIZE 10
/* All kinds of OPs used by the DNN */
#define SETUP_OP_RESOLVER                                                      \
  do {                                                                         \
    TF_LITE_ENSURE_STATUS(op_resolver.AddAdd()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddConv2D()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddDepthwiseConv2D()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddDequantize()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddMaxPool2D()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddPad()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddQuantize()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddRelu()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddRelu6()); \
    TF_LITE_ENSURE_STATUS(op_resolver.AddReshape()); \
  } while (0)

/* For intermediate tensors. */
#define TENSOR_ARENA_SIZE_KB 469
