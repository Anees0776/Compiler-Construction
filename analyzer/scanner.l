%{
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int line_number = 1;
int keyword_count = 0, identifier_count = 0, numeric_count = 0;
int literal_count = 0, boolean_constant_count = 0, operator_count = 0;
int punctuation_count = 0, comment_count = 0, error_count = 0;

FILE *tokens_file = NULL;
FILE *errors_file = NULL;
FILE *summary_file = NULL;

static void emit_token(const char *type, const char *lexeme, const char *attribute)
{
    if (attribute != NULL)
        printf("Line %d: %s -> %s [%s]\n", line_number, type, lexeme, attribute);
    else
        printf("Line %d: %s -> %s\n", line_number, type, lexeme);

    if (attribute != NULL)
        fprintf(tokens_file, "Line %d: %s -> %s [%s]\n", line_number, type, lexeme, attribute);
    else
        fprintf(tokens_file, "Line %d: %s -> %s\n", line_number, type, lexeme);
}

static void emit_error(const char *message, const char *lexeme)
{
    printf("Line %d: ERROR -> %s \"%s\"\n", line_number, message, lexeme);
    fprintf(errors_file, "Line %d: ERROR -> %s \"%s\"\n", line_number, message, lexeme);
    error_count++;
}

static void emit_length_token(const char *type, const char *lexeme, int length)
{
    char attribute[64];
    snprintf(attribute, sizeof(attribute), "Length=%d", length);
    emit_token(type, lexeme, attribute);
}

    /* Count visible characters. Each valid escape sequence counts as one. */
static int visible_string_length(const char *lexeme)
{
    int length = 0;
    size_t i;
    size_t total = strlen(lexeme);

    for (i = 1; i + 1 < total; i++) {
        if (lexeme[i] == '\\' && i + 1 < total - 1)
            i++;
        length++;
    }
    return length;
}

static void write_summary(void)
{
    fprintf(summary_file, "========== TOKEN SUMMARY ==========\n\n");
    fprintf(summary_file, "Keywords: %d\n", keyword_count);
    fprintf(summary_file, "Identifiers: %d\n", identifier_count);
    fprintf(summary_file, "Numeric literals: %d\n", numeric_count);
    fprintf(summary_file, "String/character literals: %d\n", literal_count);
    fprintf(summary_file, "Boolean literals/constants: %d\n", boolean_constant_count);
    fprintf(summary_file, "Operators: %d\n", operator_count);
    fprintf(summary_file, "Punctuations: %d\n", punctuation_count);
    fprintf(summary_file, "Comments ignored: %d\n", comment_count);
    fprintf(summary_file, "Lexical errors: %d\n", error_count);
}

%}

%option noyywrap
%option nodefault

DIGIT       [0-9]
HEX         0[xX][0-9A-Fa-f]+
INTEGER     [0-9]+
WORD        [A-Za-z_][A-Za-z0-9_]*

    /* Roll number L1F23BSCS0776: A = 7+7+6 = 20; A mod 3 = 2.
   Identifier begins with "An" and contains at least one underscore. */
ID          An[A-Za-z0-9]*_[A-Za-z0-9_]*

%%

[ \t\r]+                    ;
\n                           { line_number++; }

    /* Single-line comments: standard // and personalized @@ (V=3, odd). */
"//"[^\n]*                  { comment_count++; }
"@@"[^\n]*                  { comment_count++; }

    /* Strings: allowed escapes are \n, \t, \", and \\. Minimum length = N mod 5 + 1 = 1. */
\"                          {
                                char buffer[4096];
                                int length = 0;
                                int bad_escape = 0;
                                int closed = 0;

                                buffer[length++] = '"';

                                for (;;) {
                                    int c = input();

                                    if (c == EOF || c == '\n') {
                                        if (c == '\n')
                                            line_number++;
                                        buffer[length] = '\0';
                                        if (bad_escape)
                                            emit_error("Invalid escape sequence", buffer);
                                        else
                                            emit_error("Unterminated string", buffer);
                                        break;
                                    }

                                    if (length < (int)sizeof(buffer) - 2)
                                        buffer[length++] = (char)c;

                                    if (c == '\\') {
                                        int escaped = input();
                                        if (escaped == EOF || escaped == '\n') {
                                            if (escaped == '\n')
                                                line_number++;
                                            buffer[length] = '\0';
                                            emit_error("Unterminated string", buffer);
                                            break;
                                        }
                                        if (length < (int)sizeof(buffer) - 2)
                                            buffer[length++] = (char)escaped;
                                        if (escaped != 'n' && escaped != 't' &&
                                            escaped != '"' && escaped != '\\')
                                            bad_escape = 1;
                                    } else if (c == '"') {
                                        closed = 1;
                                        break;
                                    }
                                }

                                if (closed) {
                                    int visible;
                                    buffer[length] = '\0';
                                    visible = visible_string_length(buffer);
                                    if (bad_escape)
                                        emit_error("Invalid escape sequence", buffer);
                                    else if (visible < 1)
                                        emit_error("String must contain at least 1 visible character", buffer);
                                    else {
                                        emit_length_token("STRING", buffer, visible);
                                        literal_count++;
                                    }
                                }
                            }

    /* Valid character literal: one character or one approved escape. */
\'([^\\'\n]|\\[nt'\\])\'   {
                                emit_length_token("CHARACTER", yytext, 1);
                                literal_count++;
                            }

    /* Invalid character literals. */
\'([^'\n]|\\.)*\'          { emit_error("Invalid character literal", yytext); }
\'[^'\n]*                   { emit_error("Invalid character literal", yytext); }

    /* Malformed numeric formats: decimal floating/scientific forms are not assigned. */
{DIGIT}+\.{DIGIT}*\.{DIGIT}* { emit_error("Malformed Number", yytext); }
{DIGIT}+\.{DIGIT}*([eE][+-]?[A-Za-z0-9]*)? { emit_error("Malformed Number", yytext); }
{DIGIT}+[eE][+-]?[A-Za-z0-9]* { emit_error("Malformed Number", yytext); }
0[bB][0-9]+                  { emit_error("Malformed Number", yytext); }

    /* Valid hexadecimal and decimal integers (A mod 4 = 0). */
{HEX}                         {
                                char attribute[80];
                                snprintf(attribute, sizeof(attribute), "Value=%s", yytext);
                                emit_token("HEX", yytext, attribute);
                                numeric_count++;
                            }

    /* Invalid hex: catches 0xG5, 0x1G, and bare 0x. Valid hex wins ties above. */
0[xX][A-Za-z0-9_]*            { emit_error("Malformed Number", yytext); }

{INTEGER}                     {
                                char attribute[80];
                                snprintf(attribute, sizeof(attribute), "Value=%s", yytext);
                                emit_token("INTEGER", yytext, attribute);
                                numeric_count++;
                            }

    /* Exactly 16 keywords: 8 English, 4 Roman Urdu, 4 personalized. */
"if"|"else"|"while"|"for"|"int"|"float"|"return"|"print"|"agar"|"warna"|"jabtak"|"dikhao"|"Anees$"|"Ahmad@"|"L1F23BSCS0776#"|"AnEnd$" {
                                emit_token("KEYWORD", yytext, NULL);
                                keyword_count++;
                            }

    /* Personalized Boolean literals and predefined constants. */
"haan$"|"nahin$"              {
                                emit_token("BOOLEAN", yytext, NULL);
                                boolean_constant_count++;
                            }

"MAX@"|"PI#"                  {
                                emit_token("CONSTANT", yytext, NULL);
                                boolean_constant_count++;
                            }

    /* Personalized identifier rule. Keywords appear before this rule. */
{ID}                           {
                                emit_length_token("IDENTIFIER", yytext, (int)yyleng);
                                identifier_count++;
                            }

    /* Catch digit strings followed directly by letters as malformed numbers. */
{DIGIT}+[A-Za-z_][A-Za-z0-9_]* {
                                emit_error("Malformed Number or invalid identifier pattern", yytext);
                            }

{WORD}                          { emit_error("Invalid identifier pattern", yytext); }

    /* Exactly five operators. */
"+"                             { emit_token("OPERATOR", yytext, NULL); operator_count++; }
">="                            { emit_token("OPERATOR", yytext, NULL); operator_count++; }
":="                            { emit_token("OPERATOR", yytext, NULL); operator_count++; }
"<<<"                           { emit_token("OPERATOR", yytext, NULL); operator_count++; }
"%%="                           { emit_token("OPERATOR", yytext, NULL); operator_count++; }

    /* Incomplete or invalid custom operators. */
">"|"&"|":"|"<"|"<<"|"%"|"%%" {
                                emit_error("Incomplete or invalid custom operator", yytext);
                            }

    /* Punctuation. */
";"|","|"("|")"|"{"|"}"|"["|"]" {
                                emit_token("PUNCTUATION", yytext, NULL);
                                punctuation_count++;
                            }

.                               { emit_error("Unknown symbol", yytext); }

%%

int main(int argc, char **argv)
{
    if (argc > 2) {
        fprintf(stderr, "Usage: %s [input-file]\n", argv[0]);
        return 1;
    }

    tokens_file = fopen("tokens.txt", "w");
    errors_file = fopen("errors.txt", "w");
    summary_file = fopen("summary.txt", "w");

    if (tokens_file == NULL || errors_file == NULL || summary_file == NULL) {
        fprintf(stderr, "Unable to create output files.\n");
        if (tokens_file) fclose(tokens_file);
        if (errors_file) fclose(errors_file);
        if (summary_file) fclose(summary_file);
        return 1;
    }

    if (argc == 2) {
        yyin = fopen(argv[1], "r");
        if (yyin == NULL) {
            perror(argv[1]);
            fclose(tokens_file);
            fclose(errors_file);
            fclose(summary_file);
            return 1;
        }
    }

    yylex();
    write_summary();

    if (argc == 2)
        fclose(yyin);

    fclose(tokens_file);
    fclose(errors_file);
    fclose(summary_file);

    return error_count == 0 ? 0 : 2;
}
