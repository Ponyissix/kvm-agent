# What is not ours

The code in this repository is under the MIT licence in [LICENSE](LICENSE). These files come from others:

| File | From | Licence |
|---|---|---|
| `box/build/det_npu2.axmodel`, `box/build/rec_npu2.axmodel` | [AXERA-TECH/PPOCR_v6](https://huggingface.co/AXERA-TECH/PPOCR_v6) on Hugging Face, `axmodel/ax620e`, unchanged: PP-OCRv6 converted and quantized for Axera's chip | MIT, as stated on that page. It gives no copyright line and no licence file of its own; the MIT text is the one in [LICENSE](LICENSE) |
| `box/build/keys.txt` | The list of characters of the same models, one to a line | as the models |
| The original models | PP-OCRv6 from [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR) by PaddlePaddle | Apache 2.0, full text in [licenses/Apache-2.0.txt](licenses/Apache-2.0.txt) |

Not in the repository, because their licence does not allow it: six header files of Axera's AX620E SDK (`ax_base_type.h`, `ax_global_type.h`, `ax_ivps_api.h`, `ax_ivps_type.h`, `ax_pool_type.h`, `ax_sys_api.h`), which belong in `box/src/ax/`. They are needed only to rebuild `box/build/libeye.so`. While running, it uses Axera's libraries that are in the box since the factory.

SHA-256:

```
64922780f0ad861fb70016c00b6923c9564c464597d55700e6ab7cd5172628fe  det_npu2.axmodel
2a08c6dd5e6f55a6470b66403858634aa70c44d4a84e601442e525d54525ed41  rec_npu2.axmodel
```
