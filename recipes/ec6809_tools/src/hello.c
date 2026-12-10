/* hello.c - first C program for NitrOS-9 on the EC-6809.
 *
 * On the board (Level 2):  c3 hello.c -f=hello ; hello
 *
 * On the PC:
 *     . recipes/ec6809_tools/c3env.sh
 *     c3 hello.c -f=hello
 * then send "hello" to the board with Kermit (binary), and on the board:
 *     attr hello r w e pr pe
 *     hello
 */
#include <stdio.h>

main()
{
    printf("Hello from the EC-6809!\n");
    return 0;
}
