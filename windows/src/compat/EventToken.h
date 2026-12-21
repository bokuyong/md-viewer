/* WebView2.h가 include하는 Windows SDK 헤더. mingw-w64/zig에는 없어서 같은 정의를 둔다. */
#ifndef __eventtoken_h__
#define __eventtoken_h__
#ifdef __cplusplus
extern "C" {
#endif
typedef struct EventRegistrationToken {
  __int64 value;
} EventRegistrationToken;
#ifdef __cplusplus
}
#endif
#endif
