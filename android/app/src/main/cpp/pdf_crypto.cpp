#include <jni.h>
#include <qpdf/QPDF.hh>
#include <qpdf/QPDFExc.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFWriter.hh>
#include <string>

namespace {
std::string path(JNIEnv* env, jstring value) {
    const auto* chars = env->GetStringUTFChars(value, nullptr);
    if (!chars) return {};
    std::string result(chars);
    env->ReleaseStringUTFChars(value, chars);
    return result;
}

std::string secret(JNIEnv* env, jbyteArray value) {
    if (!value) return {};
    const auto size = env->GetArrayLength(value);
    if (size > 127) return {};
    std::string result(size, '\0');
    env->GetByteArrayRegion(value, 0, size, reinterpret_cast<jbyte*>(result.data()));
    return result;
}

bool has_signature(QPDF& pdf) {
    for (auto object: pdf.getAllObjects()) {
        if (object.isDictionary() &&
            (object.getKey("/Type").isNameAndEquals("/Sig") ||
             (object.hasKey("/ByteRange") && object.hasKey("/Contents")))) {
            return true;
        }
    }
    return false;
}
}

extern "C" JNIEXPORT jint JNICALL
Java_app_scanflow_scanflow_PdfTools_readPageCount(
    JNIEnv* env, jobject, jstring source, jbyteArray current) {
    try {
        const auto password = secret(env, current);
        if (password.find('\0') != std::string::npos) return -4;
        QPDF pdf;
        pdf.setSuppressWarnings(true);
        pdf.setAttemptRecovery(false);
        pdf.processFile(path(env, source).c_str(), password.c_str());
        return static_cast<jint>(QPDFPageDocumentHelper(pdf).getAllPages().size());
    } catch (const QPDFExc& error) {
        return error.getErrorCode() == qpdf_e_password ? -1 : -4;
    } catch (...) {
        return -4;
    }
}

extern "C" JNIEXPORT jint JNICALL
Java_app_scanflow_scanflow_PdfTools_transform(
    JNIEnv* env, jobject, jstring source, jstring destination,
    jbyteArray current, jbyteArray desired, jboolean remove, jboolean signed_ok) {
    try {
        const auto old_password = secret(env, current);
        const auto new_password = secret(env, desired);
        if (old_password.find('\0') != std::string::npos ||
            new_password.find('\0') != std::string::npos ||
            (!remove && new_password.empty())) return 4;
        QPDF pdf;
        pdf.setSuppressWarnings(true);
        pdf.setAttemptRecovery(false);
        pdf.processFile(path(env, source).c_str(), old_password.c_str());
        const auto encrypted = pdf.isEncrypted();
        if (encrypted && !pdf.ownerPasswordMatched()) return 2;
        if (remove && !encrypted) return 5;
        if (!signed_ok && has_signature(pdf)) return 3;
        const auto output = path(env, destination);
        QPDFWriter writer(pdf, output.c_str());
        writer.setPreserveEncryption(false);
        if (!remove) {
            writer.setR6EncryptionParameters(
                new_password.c_str(), new_password.c_str(), true, true, true,
                true, true, true, qpdf_r3p_full, true);
        }
        writer.write();
        return 0;
    } catch (const QPDFExc& error) {
        return error.getErrorCode() == qpdf_e_password ? 1 : 4;
    } catch (...) {
        return 4;
    }
}
