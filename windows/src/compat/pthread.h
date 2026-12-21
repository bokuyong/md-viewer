/* core/mdview/mdview.c가 쓰는 pthread_once만 Win32 InitOnce로 대체하는 최소 shim.
 * winpthread(DLL/정적 라이브러리)에 의존하지 않기 위해 core 파일 수정 없이 include 경로로 끼워 넣는다.
 * Windows가 아닌 환경(맥 단위 테스트)에서는 시스템 pthread.h를 그대로 쓴다. */
#ifndef MDV_COMPAT_PTHREAD_H
#define MDV_COMPAT_PTHREAD_H

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

typedef INIT_ONCE pthread_once_t;
#define PTHREAD_ONCE_INIT INIT_ONCE_STATIC_INIT

static BOOL CALLBACK mdv_once_tramp(PINIT_ONCE once, PVOID param, PVOID *ctx) {
  (void)once; (void)ctx;
  ((void (*)(void))param)();
  return TRUE;
}

static inline int pthread_once(pthread_once_t *once, void (*fn)(void)) {
  return InitOnceExecuteOnce(once, mdv_once_tramp, (PVOID)fn, NULL) ? 0 : -1;
}
#else
#include_next <pthread.h>
#endif

#endif
