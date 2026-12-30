#ifndef MODULE_H
#define MODULE_H

//Struct
// Also the config of the main server: a virtual host without any App directive (banned page of fail2ban) gets that one, no name nor stats
typedef struct {
	const char *cloudname;
	const char *jwkPem;
	const char *name;
	cJSON *permissions;
	int autologin;
	int remoteUser;
	apr_shm_t *shm_hits;
	apr_shm_t * shm_lasttime;
	apr_proc_mutex_t *mutex;
} configVH;

//Global variable
extern module AP_MODULE_DECLARE_DATA app_module;

//Global function
int authorization2(request_rec *r, const char *permission, int strict);

#endif
