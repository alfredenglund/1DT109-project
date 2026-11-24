// This ifndef is to avoid including this header multiple times
#ifndef _RUN_NN_HH_
#define _RUN_NN_HH_

#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"

#include "model_data.hh"
#include "test_setup_info.h"

int work() {

  /**
   * Load model as bytes.
   * Model is in model_data.hh (generated with xxd command from .tflite file).
   * TFLITE_MODEL_NAME is defined in test_setup_info.h for each model.
   */
  const tflite::Model *model = ::tflite::GetModel(TFLITE_MODEL_NAME);

  /**
   * Create a resolver to map the operators required in the .tflite model to
   *   their C++ implementation in tflite-micro library.
   * OP_RESOLVER_SIZE defined in test_setup_info.h.
   * SETUP_OP_RESOLVER is a sequence of function calls, defined in
   *   test_setup_info.c.
   */
  tflite::MicroMutableOpResolver<OP_RESOLVER_SIZE> op_resolver;
  SETUP_OP_RESOLVER;

  /**
   * There is no memory management on a bare-metal board.
   * So we need to define a tensor arena, for the model to store the
   *   intermediate tensors. It works like a scratchpad.
   * TENSOR_ARENA_SIZE_KB defined in test_setup_info.h.
   */
  const int tensor_arena_size = TENSOR_ARENA_SIZE_KB * 1024;
  uint8_t tensor_arena[tensor_arena_size];

  /**
   * Create an interpreter which reads and executes the model
   */
  tflite::MicroInterpreter interpreter(model, op_resolver, tensor_arena,
                                       tensor_arena_size);
  interpreter.AllocateTensors();

  /**
   * Get pointers to the input and output of the model
   */
  TfLiteTensor *input = interpreter.input(0);
  TFLITE_CHECK_NE(input, nullptr);

  TfLiteTensor *output = interpreter.output(0);
  TFLITE_CHECK_NE(output, nullptr);

  /**
   * Copy the input data into the model, and invoke inference (forward-pass)
   */
  memcpy(input->data.data, input_data, input->bytes);

  TF_LITE_ENSURE_STATUS(interpreter.Invoke());

  /**
   * Reading output from the model. In this program, they are just
   *   printed to the console.
   */
  for (size_t o = 0; o < interpreter.outputs_size(); ++o) {
    TfLiteTensor *out = interpreter.output(o);
    TFLITE_CHECK_NE(out, nullptr);
    int num_elements = 1;
    for (int d = 0; d < out->dims->size; ++d) {
      num_elements *= out->dims->data[d];
    }
    if (out->type == kTfLiteFloat32) {
      const float *data = (const float *)out->data.data;
      for (int i = 0; i < num_elements; ++i) {
        MicroPrintf("%d %f", i, static_cast<double>(data[i]));
      }
    } else if (out->type == kTfLiteInt8) {
      const int8_t *data = (const int8_t *)out->data.data;
      for (int i = 0; i < num_elements; ++i) {
        MicroPrintf("%d %d", i, static_cast<int>(data[i]));
      }
    } else if (out->type == kTfLiteUInt8) {
      const uint8_t *data = (const uint8_t *)out->data.data;
      for (int i = 0; i < num_elements; ++i) {
        MicroPrintf("%d %u", i, static_cast<unsigned>(data[i]));
      }
    } else if (out->type == kTfLiteInt32) {
      const int32_t *data = (const int32_t *)out->data.data;
      for (int i = 0; i < num_elements; ++i) {
        MicroPrintf("%d %d", i, data[i]);
      }
    }
  }

  return 0;
}

#endif // _RUN_NN_HH_
