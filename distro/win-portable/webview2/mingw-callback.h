// MinGW has ComPtr but lacks the WRL delegate used by Qt's WebView2 plugin.
#pragma once
#include <atomic>
#include <wrl/client.h>
#include "webview-iids.h"
#ifndef Q_ASSERT_SUCCEEDED
#define Q_ASSERT_SUCCEEDED(hr) Q_ASSERT(SUCCEEDED(hr));
#endif

namespace Microsoft::WRL {
template<class I, class F, class Signature = decltype(&I::Invoke)>
class WebViewHandler;

template<class I, class F, class... Args>
class WebViewHandler<I, F, HRESULT (STDMETHODCALLTYPE I::*)(Args...)> final : public I {
    std::atomic<ULONG> refs{1};
    F fn;
public:
    explicit WebViewHandler(F callback) : fn(std::move(callback)) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (id != IID_IUnknown && id != __uuidof(I)) return E_NOINTERFACE;
        *out = static_cast<I *>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG left = --refs;
        if (!left) delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE Invoke(Args... args) override { return fn(args...); }
};

template<class I, class F>
ComPtr<I> Callback(F fn) {
    ComPtr<I> ptr;
    ptr.Attach(new WebViewHandler<I, F>(std::move(fn)));
    return ptr;
}
}
