**********************************************************
* Copyright Cognitus, an IBM Company, 2026
**********************************************************
* Cognitus Consulting, LLC Confidential
**********************************************************
*
*  [2019] - [2025] Cognitus Consulting, LLC
*  All Rights Reserved.
*
* NOTICE:  All information contained herein is, and remains
* the property of Cognitus Consulting, LLC and its suppliers,
* if any. The intellectual and technical concepts contained
* herein are proprietary to Cognitus Consulting, LLC and its
* suppliers and may be covered by U.S. and Foreign Patents,
* patents in process, and are protected by trade secret or
* copyright law. Dissemination of this information or
* reproduction of this material is strictly forbidden unless
* prior written permission is obtained from Cognitus
* Consulting LLC.
**********************************************************
* VERSION CONTROL (Most recent on top):
*
* RELEASE: SAPK-232COINCGDC (CIS-AD S/4 Hana 2023)
*
* DESCRIPTION: ABAP Unit tests for method FILTER_EMPLOYEES_PAYROLL
**********************************************************
*
* NOTES:
*   The method under test uses a class-level attribute GT_ALCSRC
*   and filters/populates the changing range parameter CT_PERSONNELNO.
*
*   To test the method we declare the test class as a LOCAL FRIEND
*   of the global class so the test can directly set GT_ALCSRC
*   (test-seam via FRIENDS).  In the global class add:
*
*     CLASS ltcl_filter_employees_payroll DEFINITION DEFERRED.
*     CLASS zcl_<your_class> DEFINITION LOCAL FRIENDS
*                                  ltcl_filter_employees_payroll.
*
**********************************************************

CLASS ltcl_filter_employees_payroll DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.

    TYPES: lty_r_pernr TYPE RANGE OF pernr_d.

    DATA: mo_cut TYPE REF TO zcl_<your_class>.  "Class under test

    "--- Framework hooks ---------------------------------------------
    METHODS:
      setup,
      teardown.

    "--- Test helper -------------------------------------------------
    METHODS:
      build_alcsrc
        IMPORTING it_pernr TYPE string_table.

    "--- Test methods ------------------------------------------------
    "Scenario 1: ct_personnelno is initial - populate from gt_alcsrc
    METHODS:
      populate_when_input_empty        FOR TESTING,
      populate_skips_initial_pernr     FOR TESTING,
      populate_removes_duplicates      FOR TESTING,
      populate_sorts_ascending         FOR TESTING,
      populate_empty_source_no_change  FOR TESTING,

    "Scenario 2: ct_personnelno is supplied - filter against gt_alcsrc
      filter_keeps_matching_pernrs     FOR TESTING,
      filter_removes_unmatched_pernrs  FOR TESTING,
      filter_removes_all_when_no_match FOR TESTING,
      filter_keeps_all_when_all_match  FOR TESTING,

    "Scenario 3: Combined / edge cases
      both_tables_initial              FOR TESTING.

ENDCLASS.


CLASS ltcl_filter_employees_payroll IMPLEMENTATION.

  METHOD setup.
    CREATE OBJECT mo_cut.
    CLEAR mo_cut->gt_alcsrc.
  ENDMETHOD.

  METHOD teardown.
    CLEAR mo_cut->gt_alcsrc.
    FREE mo_cut.
  ENDMETHOD.

  METHOD build_alcsrc.
    "Populate the class-level GT_ALCSRC with the pernrs supplied.
    CLEAR mo_cut->gt_alcsrc.
    LOOP AT it_pernr INTO DATA(lv_pernr).
      APPEND VALUE #( pernr = lv_pernr ) TO mo_cut->gt_alcsrc.
    ENDLOOP.
  ENDMETHOD.

*----------------------------------------------------------------------*
* SCENARIO 1 - ct_personnelno is INITIAL: fill from gt_alcsrc
*----------------------------------------------------------------------*
  METHOD populate_when_input_empty.
    "Given: GT_ALCSRC has three distinct pernrs, CT_PERSONNELNO is empty
    build_alcsrc( VALUE #( ( `00001001` )
                           ( `00001002` )
                           ( `00001003` ) ) ).
    DATA lt_personnelno TYPE lty_r_pernr.

    "When:  the method is executed
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: all three pernrs exist as INCLUDE/EQUAL ranges
    cl_abap_unit_assert=>assert_equals(
      exp = 3
      act = lines( lt_personnelno )
      msg = 'All distinct pernrs should be moved into CT_PERSONNELNO' ).

    LOOP AT lt_personnelno ASSIGNING FIELD-SYMBOL(<fs>).
      cl_abap_unit_assert=>assert_equals(
        exp = 'I'  act = <fs>-sign
        msg = 'Sign must be INCLUDE' ).
      cl_abap_unit_assert=>assert_equals(
        exp = 'EQ' act = <fs>-option
        msg = 'Option must be EQUAL' ).
    ENDLOOP.
  ENDMETHOD.

  METHOD populate_skips_initial_pernr.
    "Given: GT_ALCSRC contains one row with initial pernr
    CLEAR mo_cut->gt_alcsrc.
    APPEND VALUE #( pernr = '00001001' ) TO mo_cut->gt_alcsrc.
    APPEND VALUE #( pernr = ''         ) TO mo_cut->gt_alcsrc. "must be skipped
    APPEND VALUE #( pernr = '00001002' ) TO mo_cut->gt_alcsrc.
    DATA lt_personnelno TYPE lty_r_pernr.

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: the initial pernr is NOT transferred
    cl_abap_unit_assert=>assert_equals(
      exp = 2
      act = lines( lt_personnelno )
      msg = 'Rows with initial pernr must be filtered out' ).

    READ TABLE lt_personnelno WITH KEY low = ''
         TRANSPORTING NO FIELDS.
    cl_abap_unit_assert=>assert_subrc(
      exp = 4
      msg = 'Range table must not contain an initial LOW entry' ).
  ENDMETHOD.

  METHOD populate_removes_duplicates.
    "Given: GT_ALCSRC has duplicate pernrs
    build_alcsrc( VALUE #( ( `00001001` )
                           ( `00001002` )
                           ( `00001001` )
                           ( `00001002` )
                           ( `00001003` ) ) ).
    DATA lt_personnelno TYPE lty_r_pernr.

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: duplicates removed, three unique values remain
    cl_abap_unit_assert=>assert_equals(
      exp = 3
      act = lines( lt_personnelno )
      msg = 'Duplicate pernrs must be eliminated' ).
  ENDMETHOD.

  METHOD populate_sorts_ascending.
    "Given: Out-of-order pernrs
    build_alcsrc( VALUE #( ( `00001003` )
                           ( `00001001` )
                           ( `00001002` ) ) ).
    DATA lt_personnelno TYPE lty_r_pernr.

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: result is sorted ascending by LOW
    cl_abap_unit_assert=>assert_equals(
      exp = '00001001' act = lt_personnelno[ 1 ]-low
      msg = 'First entry must be the smallest pernr' ).
    cl_abap_unit_assert=>assert_equals(
      exp = '00001002' act = lt_personnelno[ 2 ]-low
      msg = 'Second entry must be the middle pernr' ).
    cl_abap_unit_assert=>assert_equals(
      exp = '00001003' act = lt_personnelno[ 3 ]-low
      msg = 'Third entry must be the largest pernr' ).
  ENDMETHOD.

  METHOD populate_empty_source_no_change.
    "Given: Both GT_ALCSRC and CT_PERSONNELNO empty
    CLEAR mo_cut->gt_alcsrc.
    DATA lt_personnelno TYPE lty_r_pernr.

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: output remains empty
    cl_abap_unit_assert=>assert_initial(
      act = lt_personnelno
      msg = 'CT_PERSONNELNO must stay empty when GT_ALCSRC is empty' ).
  ENDMETHOD.

*----------------------------------------------------------------------*
* SCENARIO 2 - ct_personnelno is SUPPLIED: filter by gt_alcsrc
*----------------------------------------------------------------------*
  METHOD filter_keeps_matching_pernrs.
    "Given: GT_ALCSRC has 1001 & 1002;  CT has 1001 & 1002
    build_alcsrc( VALUE #( ( `00001001` )
                           ( `00001002` ) ) ).

    DATA(lt_personnelno) = VALUE lty_r_pernr(
      sign = 'I' option = 'EQ'
      ( low = '00001001' )
      ( low = '00001002' ) ).

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: both entries remain intact
    cl_abap_unit_assert=>assert_equals(
      exp = 2
      act = lines( lt_personnelno )
      msg = 'Matching pernrs must be preserved' ).
  ENDMETHOD.

  METHOD filter_removes_unmatched_pernrs.
    "Given: GT_ALCSRC has only 1001, but CT has 1001 and 9999
    build_alcsrc( VALUE #( ( `00001001` ) ) ).

    DATA(lt_personnelno) = VALUE lty_r_pernr(
      sign = 'I' option = 'EQ'
      ( low = '00001001' )
      ( low = '00009999' ) ).  "does NOT exist in GT_ALCSRC

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: only the matching entry survives
    cl_abap_unit_assert=>assert_equals(
      exp = 1
      act = lines( lt_personnelno )
      msg = 'Unmatched pernrs must be removed' ).

    cl_abap_unit_assert=>assert_equals(
      exp = '00001001'
      act = lt_personnelno[ 1 ]-low
      msg = 'Remaining pernr must be the matching one' ).
  ENDMETHOD.

  METHOD filter_removes_all_when_no_match.
    "Given: GT_ALCSRC has 1001 but CT has only 9999
    build_alcsrc( VALUE #( ( `00001001` ) ) ).

    DATA(lt_personnelno) = VALUE lty_r_pernr(
      sign = 'I' option = 'EQ'
      ( low = '00009999' ) ).

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: CT becomes empty
    cl_abap_unit_assert=>assert_initial(
      act = lt_personnelno
      msg = 'When nothing matches CT_PERSONNELNO must be empty' ).
  ENDMETHOD.

  METHOD filter_keeps_all_when_all_match.
    "Given: GT_ALCSRC is a superset of CT
    build_alcsrc( VALUE #( ( `00001001` )
                           ( `00001002` )
                           ( `00001003` )
                           ( `00001004` ) ) ).

    DATA(lt_personnelno) = VALUE lty_r_pernr(
      sign = 'I' option = 'EQ'
      ( low = '00001002' )
      ( low = '00001003' ) ).

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: both entries remain
    cl_abap_unit_assert=>assert_equals(
      exp = 2
      act = lines( lt_personnelno )
      msg = 'All entries that exist in GT_ALCSRC must be kept' ).
  ENDMETHOD.

*----------------------------------------------------------------------*
* SCENARIO 3 - Combined edge case
*----------------------------------------------------------------------*
  METHOD both_tables_initial.
    "Given: Neither side has data
    CLEAR mo_cut->gt_alcsrc.
    DATA lt_personnelno TYPE lty_r_pernr.

    "When
    mo_cut->filter_employees_payroll(
      CHANGING ct_personnelno = lt_personnelno ).

    "Then: nothing happens; no runtime error
    cl_abap_unit_assert=>assert_initial(
      act = lt_personnelno
      msg = 'Empty in - empty out' ).
  ENDMETHOD.

ENDCLASS.
