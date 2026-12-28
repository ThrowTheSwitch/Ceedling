#include "skips.h"

int skips_scale(int value)
{
  int result = value;
#ifdef SKIPS_FEATURE_OFF
  if (result > 10)
  {
    result = 10;
    result += 1;
    result += 2;
  }
#endif
  result *= 2;
  /* A compiler
     can drop
     a comment
     as long as
     this one
     and put
     one line marker
     in its place */
  result += 1;
#include "skips_trace.h"








  return result;
}
