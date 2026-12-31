#include "unity.h"
#include "ceedling.h"
#include TEST_PARTIAL_ALL_MODULE(skips)

void setUp(void) {}
void tearDown(void) {}

void test_skips_scale(void)
{
  TEST_ASSERT_EQUAL_INT(7, skips_scale(3));
}
