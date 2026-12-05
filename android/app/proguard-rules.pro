# ONNX Runtime's native Android library looks up its Java classes by name.
-keep class ai.onnxruntime.** { *; }
-keep class com.googlecode.tesseract.** { *; }
-keep class com.googlecode.leptonica.** { *; }
-keep class app.scanflow.scanflow.PdfTools { native <methods>; }
