# Bundled model provenance

## U²-NetP (background removal)

| Item | Value |
| --- | --- |
| File | `android/app/src/main/assets/segmentation/u2netp.onnx` |
| Size | 4,574,861 bytes |
| SHA-256 | `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8` (verified against the bundled file) |
| Downloaded from | <https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx> (rembg, MIT. rembg states that model weights keep their own licenses.) |
| Conversion history | ONNX export of the original PyTorch `u2netp.pth` published by the U²-Net authors. The copy is byte-for-byte unchanged, as the independent mirror <https://huggingface.co/nfa04/u2netp-onnx> also states, listing the same size and SHA-256. ScanFlow does not modify, quantize or retrain the model. |
| Upstream | <https://github.com/xuebinqin/U-2-Net> (repository license: Apache-2.0) |
| License | Apache-2.0. The text ships in the APK as `assets/segmentation/U2NET-LICENSE.txt`. Upstream has no NOTICE file, so no additional notice text must be carried. |
| Licensing evidence | In <https://github.com/xuebinqin/U-2-Net/issues/208> (25 May 2021), the author Xuebin Qin wrote: *"All the released codes and models in this repo follow the same license currently. If you want to use them to your applications, please check the datasets licenses, which are not controlled by us."* |
| Citation | Xuebin Qin, Zichen Zhang, Chenyang Huang, Masood Dehghan, Osmar R. Zaiane and Martin Jagersand. *U²-Net: Going Deeper with Nested U-Structure for Salient Object Detection.* Pattern Recognition 106, 107404 (2020). |

### Training data consideration (unresolved)

In the same issue, the author confirmed that `u2net` and `u2netp` were trained on **DUTS** (DUTS-TR). The author releases the weights under Apache-2.0 but points users to the datasets' own licenses, which the author does not control. The [DUTS page](http://saliencydetection.net/duts/) states no license. Under its copyright claim for the ground-truth annotations it states (*"All rights reserved by the original authors of DUTS Image Dataset"*) and asks users to cite L. Wang et al., *Learning to Detect Salient Objects with Image-level Supervision*, CVPR 2017. It does not address models trained on the data.

- ScanFlow does **not** redistribute any DUTS images. It ships only the author-released weights, under the author's Apache-2.0 grant.
- Whether a dataset's terms extend to trained weights is legally unsettled. This is a residual risk, not a known license violation. Many open-source projects, including rembg, distribute these same weights.
- If this risk is unacceptable for a particular distribution channel, Remove BG can be shipped without the model (the feature would need to be disabled).

## Tesseract language data (OCR)

`eng.traineddata` and `nep.traineddata` come from [tessdata_fast 4.1.0](https://github.com/tesseract-ocr/tessdata_fast/tree/4.1.0) (Apache-2.0). Their SHA-256 values are recorded in [DECISIONS.md](DECISIONS.md).
