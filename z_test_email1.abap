*&---------------------------------------------------------------------*
*& Report Z_TEST_EMAIL1
*&---------------------------------------------------------------------*
*& Optimized HTML Email Report with configurable templates,
*& dynamic table rendering, error handling, and logging.
*&---------------------------------------------------------------------*
REPORT z_test_email1.

*----------------------------------------------------------------------*
* Selection Screen
*----------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-001.
  PARAMETERS: p_tmplid TYPE char30 DEFAULT 'TS_APPROVAL' OBLIGATORY,
              p_recip  TYPE ad_smtpadr DEFAULT 'analla@cognitus.com' OBLIGATORY LOWER CASE,
              p_subjct TYPE so_obj_des DEFAULT 'Timesheet Approval',
              p_so10   TYPE tdobname DEFAULT 'ZTEST_MAIL',
              p_test   TYPE abap_bool AS CHECKBOX DEFAULT abap_false.
  SELECTION-SCREEN SKIP.
  SELECT-OPTIONS: s_pernr FOR ( CONV char10( '' ) ) NO INTERVALS.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE TEXT-002.
  PARAMETERS: p_log TYPE abap_bool AS CHECKBOX DEFAULT abap_true.
SELECTION-SCREEN END OF BLOCK b2.

*----------------------------------------------------------------------*
* Type Definitions
*----------------------------------------------------------------------*
TYPES: BEGIN OF ty_data,
         pernr TYPE char10,
         ename TYPE char40,
         hours TYPE char10,
       END OF ty_data,
       tt_data TYPE STANDARD TABLE OF ty_data WITH EMPTY KEY.

TYPES: BEGIN OF ty_email_cfg,
         template_id          TYPE char30,
         active               TYPE boole_d,
         header_text          TYPE char100,
         header_color         TYPE char20,
         header_text_color    TYPE char20,
         footer_color         TYPE char20,
         footer_text          TYPE string,
         footer_text_color    TYPE char20,
         logo_url             TYPE string,
         logo_height          TYPE char10,
         body_bg_color        TYPE char20,
         content_bg_color     TYPE char20,
         content_border_color TYPE char20,
       END OF ty_email_cfg.

TYPES: BEGIN OF ty_log_entry,
         timestamp TYPE timestamp,
         severity  TYPE char1,    " I=Info, W=Warning, E=Error, S=Success
         message   TYPE string,
       END OF ty_log_entry,
       tt_log TYPE STANDARD TABLE OF ty_log_entry WITH EMPTY KEY.

*----------------------------------------------------------------------*
* Constants
*----------------------------------------------------------------------*
CONSTANTS: gc_severity_info    TYPE char1 VALUE 'I',
           gc_severity_warning TYPE char1 VALUE 'W',
           gc_severity_error   TYPE char1 VALUE 'E',
           gc_severity_success TYPE char1 VALUE 'S'.

*----------------------------------------------------------------------*
* Class Definition: Email Report Builder
*----------------------------------------------------------------------*
CLASS lcl_email_report DEFINITION FINAL.

  PUBLIC SECTION.
    METHODS constructor
      IMPORTING iv_template_id TYPE char30
                iv_recipient   TYPE ad_smtpadr
                iv_subject     TYPE so_obj_des
                iv_so10_name   TYPE tdobname
                iv_test_mode   TYPE abap_bool DEFAULT abap_false.

    METHODS execute
      RETURNING VALUE(rv_success) TYPE abap_bool.

    METHODS get_log
      RETURNING VALUE(rt_log) TYPE tt_log.

    METHODS display_log.

  PRIVATE SECTION.
    DATA: mv_template_id TYPE char30,
          mv_recipient   TYPE ad_smtpadr,
          mv_subject     TYPE so_obj_des,
          mv_so10_name   TYPE tdobname,
          mv_test_mode   TYPE abap_bool,
          ms_cfg         TYPE ty_email_cfg,
          mt_data        TYPE tt_data,
          mt_log         TYPE tt_log.

    METHODS log
      IMPORTING iv_severity TYPE char1
                iv_message  TYPE string.

    METHODS load_config
      RETURNING VALUE(rv_ok) TYPE abap_bool.

    METHODS load_employee_data
      IMPORTING it_pernr_range TYPE ANY TABLE OPTIONAL
      RETURNING VALUE(rv_ok)   TYPE abap_bool.

    METHODS read_so10_text
      RETURNING VALUE(rv_html) TYPE string.

    METHODS build_html_table
      RETURNING VALUE(rv_html) TYPE string.

    METHODS build_email_html
      IMPORTING iv_so10_html    TYPE string
                iv_table_html   TYPE string
      RETURNING VALUE(rv_html)  TYPE string.

    METHODS send_email
      IMPORTING iv_html           TYPE string
      RETURNING VALUE(rv_success) TYPE abap_bool.

    METHODS escape_html
      IMPORTING iv_text        TYPE clike
      RETURNING VALUE(rv_text) TYPE string.

    METHODS build_header_html
      RETURNING VALUE(rv_html) TYPE string.

    METHODS build_body_html
      IMPORTING iv_content     TYPE string
      RETURNING VALUE(rv_html) TYPE string.

    METHODS build_footer_html
      RETURNING VALUE(rv_html) TYPE string.

ENDCLASS.

*----------------------------------------------------------------------*
* Class Implementation
*----------------------------------------------------------------------*
CLASS lcl_email_report IMPLEMENTATION.

  METHOD constructor.
    mv_template_id = iv_template_id.
    mv_recipient   = iv_recipient.
    mv_subject     = iv_subject.
    mv_so10_name   = iv_so10_name.
    mv_test_mode   = iv_test_mode.
  ENDMETHOD.

  METHOD log.
    APPEND VALUE ty_log_entry(
      timestamp = utclong_current( )
      severity  = iv_severity
      message   = iv_message
    ) TO mt_log.
  ENDMETHOD.

  METHOD load_config.
    CLEAR ms_cfg.

    SELECT SINGLE template_id, active, header_text, header_color,
                  header_text_color, footer_color, footer_text,
                  footer_text_color, logo_url, logo_height,
                  body_bg_color, content_bg_color, content_border_color
      FROM zemail_tmpl_cfg
      INTO CORRESPONDING FIELDS OF @ms_cfg
      WHERE template_id = @mv_template_id
        AND active      = @abap_true.

    IF sy-subrc <> 0.
      log( iv_severity = gc_severity_warning
           iv_message  = |Template "{ mv_template_id }" not found or inactive. Using defaults.| ).

      ms_cfg = VALUE ty_email_cfg(
        template_id          = mv_template_id
        active               = abap_true
        header_text          = 'Timesheet Approval'
        header_color         = '#b7d8e8'
        header_text_color    = '#2f5d7c'
        footer_color         = '#b7d8e8'
        footer_text_color    = '#000000'
        footer_text          = |This message contains confidential information and is intended only | &&
                               |for the individual(s) addressed in the message. If you are not the | &&
                               |intended recipient, please do not disseminate, distribute, or copy this e-mail.|
        logo_url             = 'https://cognitus.com/wp-content/uploads/2025/11/cognitus-an-ibm-company.svg'
        logo_height          = '55px'
        body_bg_color        = '#dfe7f2'
        content_bg_color     = '#ffffff'
        content_border_color = '#cfcfcf'
      ).
    ELSE.
      log( iv_severity = gc_severity_info
           iv_message  = |Template "{ mv_template_id }" loaded from database.| ).
    ENDIF.

    TRANSLATE ms_cfg-logo_url TO LOWER CASE.
    rv_ok = abap_true.
  ENDMETHOD.

  METHOD load_employee_data.
    " In production, replace with actual data source (PA0001, CATSDB, etc.)
    CLEAR mt_data.

    mt_data = VALUE tt_data(
      ( pernr = '1001' ename = 'Akhil Nalla'  hours = '40' )
      ( pernr = '1002' ename = 'Ravi Kumar'   hours = '38' )
      ( pernr = '1003' ename = 'Suresh Kumar' hours = '42' )
    ).

    " Filter by selection range if provided
    IF it_pernr_range IS SUPPLIED AND it_pernr_range IS NOT INITIAL.
      DELETE mt_data WHERE pernr NOT IN it_pernr_range.
    ENDIF.

    IF mt_data IS INITIAL.
      log( iv_severity = gc_severity_warning
           iv_message  = 'No employee data found for the given selection.' ).
      rv_ok = abap_false.
    ELSE.
      log( iv_severity = gc_severity_info
           iv_message  = |{ lines( mt_data ) } employee record(s) loaded.| ).
      rv_ok = abap_true.
    ENDIF.
  ENDMETHOD.

  METHOD read_so10_text.
    DATA: lt_so10 TYPE STANDARD TABLE OF tline.

    CALL FUNCTION 'READ_TEXT'
      EXPORTING
        id       = 'ST'
        language = sy-langu
        name     = mv_so10_name
        object   = 'TEXT'
      TABLES
        lines    = lt_so10
      EXCEPTIONS
        id                      = 1
        language                = 2
        name                    = 3
        not_found               = 4
        object                  = 5
        reference_check         = 6
        wrong_access_to_archive = 7
        OTHERS                  = 8.

    IF sy-subrc <> 0.
      log( iv_severity = gc_severity_error
           iv_message  = |SO10 text "{ mv_so10_name }" could not be read (sy-subrc={ sy-subrc }).| ).
      RETURN.
    ENDIF.

    log( iv_severity = gc_severity_info
         iv_message  = |SO10 text "{ mv_so10_name }" read ({ lines( lt_so10 ) } lines).| ).

    LOOP AT lt_so10 INTO DATA(ls_so10).
      rv_html = COND #(
        WHEN ls_so10-tdline IS INITIAL
        THEN rv_html && '<br/>'
        ELSE rv_html && ls_so10-tdline && '<br/>'
      ).
    ENDLOOP.
  ENDMETHOD.

  METHOD escape_html.
    rv_text = iv_text.
    REPLACE ALL OCCURRENCES OF '&' IN rv_text WITH '&amp;'.
    REPLACE ALL OCCURRENCES OF '<' IN rv_text WITH '&lt;'.
    REPLACE ALL OCCURRENCES OF '>' IN rv_text WITH '&gt;'.
    REPLACE ALL OCCURRENCES OF '"' IN rv_text WITH '&quot;'.
  ENDMETHOD.

  METHOD build_html_table.
    DATA: lv_total_hours TYPE i VALUE 0,
          lv_hours       TYPE i.

    rv_html =
        '<table border="1" cellspacing="0" cellpadding="10" '
     && 'style="border-collapse:collapse; font-family:Arial, sans-serif; font-size:16px; width:100%; '
     && 'background-color:#ffffff;">'
     && '<thead>'
     && '<tr style="background-color:#d9d9d9; font-weight:bold;">'
     && '<th align="left" style="padding:10px;">#</th>'
     && '<th align="left" style="padding:10px;">Employee No</th>'
     && '<th align="left" style="padding:10px;">Employee Name</th>'
     && '<th align="right" style="padding:10px;">Hours</th>'
     && '</tr>'
     && '</thead>'
     && '<tbody>'.

    DATA(lv_idx) = 0.
    LOOP AT mt_data INTO DATA(ls_data).
      lv_idx += 1.
      DATA(lv_stripe) = COND string(
        WHEN lv_idx MOD 2 = 0 THEN ' background-color:#f9f9f9;'
        ELSE ''
      ).

      rv_html = rv_html
        && |<tr style="{ lv_stripe }">|
        && |<td style="padding:10px;">{ lv_idx }</td>|
        && |<td style="padding:10px;">{ escape_html( ls_data-pernr ) }</td>|
        && |<td style="padding:10px;">{ escape_html( ls_data-ename ) }</td>|
        && |<td style="padding:10px;" align="right">{ escape_html( ls_data-hours ) }</td>|
        && '</tr>'.

      lv_hours = CONV #( ls_data-hours ).
      lv_total_hours += lv_hours.
    ENDLOOP.

    " Summary footer row
    rv_html = rv_html
      && '<tr style="background-color:#e8e8e8; font-weight:bold;">'
      && |<td colspan="3" style="padding:10px;">Total ({ lines( mt_data ) } employees)</td>|
      && |<td style="padding:10px;" align="right">{ lv_total_hours }</td>|
      && '</tr>'
      && '</tbody>'
      && '</table>'.
  ENDMETHOD.

  METHOD build_header_html.
    rv_html =
        '<table width="100%" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-header_color };">|
     && '<tr><td align="center" style="padding:0;">'
     && '<table width="1200" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-header_color };">|
     && '<tr>'

     && '<td style="padding:18px 25px; width:300px; vertical-align:middle; text-align:left;">'
     && |<img src="{ ms_cfg-logo_url }" alt="Logo" style="height:{ ms_cfg-logo_height };">|
     && '</td>'

     && '<td style="padding:18px 25px; font-size:34px; color:'
     && |{ ms_cfg-header_text_color }; font-weight:bold; text-align:center; vertical-align:middle;">|
     && ms_cfg-header_text
     && '</td>'

     && '<td style="padding:18px 25px; width:300px;">&nbsp;</td>'

     && '</tr></table>'
     && '</td></tr></table>'.
  ENDMETHOD.

  METHOD build_body_html.
    rv_html =
        '<table width="100%" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-body_bg_color };">|
     && '<tr><td align="center" style="padding:35px 20px;">'
     && '<table width="1200" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-content_bg_color }|
     && |; border:1px solid { ms_cfg-content_border_color };">|
     && '<tr><td style="padding:35px; font-size:16px; color:#000000; line-height:1.8;">'
     && iv_content
     && '</td></tr></table>'
     && '</td></tr></table>'.
  ENDMETHOD.

  METHOD build_footer_html.
    rv_html =
        '<table width="100%" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-footer_color };">|
     && '<tr><td align="center" style="padding:0;">'
     && '<table width="1200" cellpadding="0" cellspacing="0" border="0" '
     && |style="background-color:{ ms_cfg-footer_color };">|
     && '<tr><td style="padding:16px 25px; text-align:center; font-size:13px; color:'
     && |{ ms_cfg-footer_text_color }; line-height:1.6;">|
     && ms_cfg-footer_text
     && '</td></tr></table>'
     && '</td></tr></table>'.
  ENDMETHOD.

  METHOD build_email_html.
    DATA(lv_content) = iv_so10_html.

    " Inject table into SO10 placeholder
    REPLACE ALL OCCURRENCES OF '&EMP_TABLE&' IN lv_content WITH iv_table_html.

    " Fallback: append table if no placeholder found
    IF lv_content NS '<table'.
      lv_content = lv_content && '<br/>' && iv_table_html.
    ENDIF.

    rv_html =
        '<!DOCTYPE html>'
     && '<html lang="en">'
     && '<head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>'
     && '<body style="margin:0; padding:0; font-family:Arial, sans-serif; '
     && |background-color:{ ms_cfg-body_bg_color };">|
     && build_header_html( )
     && build_body_html( lv_content )
     && build_footer_html( )
     && '</body></html>'.
  ENDMETHOD.

  METHOD send_email.
    rv_success = abap_false.

    DATA(lt_body) = cl_document_bcs=>string_to_soli( iv_html ).

    IF mv_test_mode = abap_true.
      log( iv_severity = gc_severity_info
           iv_message  = |TEST MODE: Email would be sent to { mv_recipient } ({ lines( lt_body ) } lines of HTML).| ).
      rv_success = abap_true.
      RETURN.
    ENDIF.

    TRY.
        DATA(lo_request) = cl_bcs=>create_persistent( ).

        DATA(lo_document) = cl_document_bcs=>create_document(
          i_type    = 'HTM'
          i_text    = lt_body
          i_subject = mv_subject ).

        lo_request->set_document( lo_document ).
        lo_request->set_sender( cl_sapuser_bcs=>create( sy-uname ) ).

        lo_request->add_recipient(
          i_recipient = cl_cam_address_bcs=>create_internet_address( mv_recipient )
          i_express   = abap_true ).

        DATA(lv_sent) = lo_request->send( i_with_error_screen = abap_true ).

        COMMIT WORK AND WAIT.

        IF lv_sent = abap_true.
          log( iv_severity = gc_severity_success
               iv_message  = |Email sent successfully to { mv_recipient }.| ).
          rv_success = abap_true.
        ELSE.
          log( iv_severity = gc_severity_warning
               iv_message  = 'Email request created but send status not confirmed.' ).
        ENDIF.

      CATCH cx_bcs INTO DATA(lx_bcs).
        log( iv_severity = gc_severity_error
             iv_message  = |BCS Error: { lx_bcs->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.

  METHOD execute.
    log( iv_severity = gc_severity_info
         iv_message  = |=== Email Report Execution Started (User: { sy-uname }, Mode: {
           COND string( WHEN mv_test_mode = abap_true THEN 'TEST' ELSE 'LIVE' ) }) ===| ).

    " Step 1: Load configuration
    IF load_config( ) = abap_false.
      rv_success = abap_false.
      RETURN.
    ENDIF.

    " Step 2: Load employee data
    IF load_employee_data( it_pernr_range = s_pernr[] ) = abap_false.
      rv_success = abap_false.
      RETURN.
    ENDIF.

    " Step 3: Read SO10 text
    DATA(lv_so10_html) = read_so10_text( ).
    IF lv_so10_html IS INITIAL.
      rv_success = abap_false.
      RETURN.
    ENDIF.

    " Step 4: Build HTML table
    DATA(lv_table_html) = build_html_table( ).

    " Step 5: Assemble full email HTML
    DATA(lv_email_html) = build_email_html(
      iv_so10_html  = lv_so10_html
      iv_table_html = lv_table_html ).

    log( iv_severity = gc_severity_info
         iv_message  = |Email HTML assembled ({ strlen( lv_email_html ) } chars).| ).

    " Step 6: Send
    rv_success = send_email( lv_email_html ).

    log( iv_severity = gc_severity_info
         iv_message  = '=== Execution Complete ===' ).
  ENDMETHOD.

  METHOD get_log.
    rt_log = mt_log.
  ENDMETHOD.

  METHOD display_log.
    DATA: lv_icon TYPE string.

    WRITE: / '─────────────────────────────────────────────────────────────────────'.
    WRITE: / ' Execution Log'.
    WRITE: / '─────────────────────────────────────────────────────────────────────'.

    LOOP AT mt_log INTO DATA(ls_log).
      lv_icon = SWITCH #( ls_log-severity
        WHEN gc_severity_info    THEN 'ℹ'
        WHEN gc_severity_warning THEN '⚠'
        WHEN gc_severity_error   THEN '✖'
        WHEN gc_severity_success THEN '✔'
        ELSE '?' ).

      CASE ls_log-severity.
        WHEN gc_severity_error.
          FORMAT COLOR COL_NEGATIVE.
        WHEN gc_severity_warning.
          FORMAT COLOR COL_TOTAL.
        WHEN gc_severity_success.
          FORMAT COLOR COL_POSITIVE.
        WHEN OTHERS.
          FORMAT COLOR OFF.
      ENDCASE.

      WRITE: / lv_icon, ls_log-message.
    ENDLOOP.

    FORMAT COLOR OFF.
    WRITE: / '─────────────────────────────────────────────────────────────────────'.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Main Execution
*----------------------------------------------------------------------*
START-OF-SELECTION.

  DATA(lo_report) = NEW lcl_email_report(
    iv_template_id = p_tmplid
    iv_recipient   = p_recip
    iv_subject     = p_subjct
    iv_so10_name   = p_so10
    iv_test_mode   = p_test ).

  DATA(lv_result) = lo_report->execute( ).

  IF p_log = abap_true.
    lo_report->display_log( ).
  ENDIF.
