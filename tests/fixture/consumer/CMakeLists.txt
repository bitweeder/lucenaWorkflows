cmake_minimum_required (VERSION 3.30...4.3.2)

project (lwFixtureConsumer LANGUAGES CXX)

find_package (lwFixture 1 CONFIG REQUIRED)

add_executable (lwFixtureConsumer main.cpp)
target_link_libraries (lwFixtureConsumer PRIVATE lwFixture::lwFixture)
