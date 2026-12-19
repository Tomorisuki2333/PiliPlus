add_library(yubagu_ort SHARED
  yubagu_ort.cpp
)
target_include_directories(yubagu_ort PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_compile_features(yubagu_ort PUBLIC cxx_std_17)
if(WIN32)
  target_compile_definitions(yubagu_ort PRIVATE NOMINMAX)
  target_compile_options(yubagu_ort PRIVATE /utf-8 /EHsc)
else()
  target_link_libraries(yubagu_ort PRIVATE dl)
  set_target_properties(yubagu_ort PROPERTIES
    CXX_VISIBILITY_PRESET hidden
    C_VISIBILITY_PRESET hidden
  )
endif()
