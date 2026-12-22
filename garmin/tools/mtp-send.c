// Sends one file into a known MTP folder id (libmtp's sendfile picks the wrong parent on Garmin watches).
// usage: send <local file> <parent folder id> <name on device>
#include <libmtp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
int main(int argc, char **argv) {
    if (argc != 4) { fprintf(stderr, "usage: send <file> <parent id> <name>\n"); return 2; }
    LIBMTP_Init();
    LIBMTP_mtpdevice_t *d = LIBMTP_Get_First_Device();
    if (!d) { fprintf(stderr, "no MTP device\n"); return 1; }
    LIBMTP_Get_Storage(d, LIBMTP_STORAGE_SORTBY_NOTSORTED);
    struct stat st;
    if (stat(argv[1], &st) != 0) { perror(argv[1]); return 1; }
    LIBMTP_file_t *f = LIBMTP_new_file_t();
    f->filename = strdup(argv[3]);
    f->filesize = st.st_size;
    f->filetype = LIBMTP_FILETYPE_UNKNOWN;
    f->parent_id = (uint32_t)strtoul(argv[2], NULL, 10);
    f->storage_id = d->storage ? d->storage->id : 0;
    int r = LIBMTP_Send_File_From_File(d, argv[1], f, NULL, NULL);
    if (r) LIBMTP_Dump_Errorstack(d); else printf("sent %s as object %u\n", argv[3], f->item_id);
    LIBMTP_Release_Device(d);
    return r ? 1 : 0;
}
