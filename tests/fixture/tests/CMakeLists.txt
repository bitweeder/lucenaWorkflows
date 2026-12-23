include (LucenaGoogleTest)
lucena_fetch_googletest()

#	Callers rely on this, e.g. for GoogleTest’s headers in `try_compile`.
if (NOT EXISTS "${googletest_SOURCE_DIR}/googletest/include/gtest/gtest.h")
	message (FATAL_ERROR "lucena_fetch_googletest didn't set googletest_SOURCE_DIR")
endif()

add_executable (lwFixtureTest lwFixtureTest.cpp)
target_link_libraries (lwFixtureTest PRIVATE lwFixture::lwFixture GTest::gtest_main)
lucena_target_defaults (lwFixtureTest)
gtest_discover_tests (lwFixtureTest)

include (LucenaInstallTest)

set (LWF_ALLOWED_DIRS)

if (LWF_KIND STREQUAL "LIBRARY")
	set (LWF_ALLOWED_DIRS
		"${CMAKE_INSTALL_INCLUDEDIR}/${PROJECT_NAME}"
		"${LUCENA_PACKAGE_DIR}"
		"${CMAKE_INSTALL_DOCDIR}"
		"${CMAKE_INSTALL_LIBDIR}"
	)
endif()

lucena_add_install_test (
	NAME lwFixtureInstall.FindPackage
	CONSUMER_DIR ../consumer
	CONSUMER lwFixtureConsumer
	ALLOWED_DIRS ${LWF_ALLOWED_DIRS}
)
