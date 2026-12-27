#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset audiomuseai##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="audiomuseai.$(pwgen -s 32 1)"
D=/disk/admin/modules/audiomuseai
B=/usr/local/modules/audiomuseai/opt/AudioMuse-AI/_internal
NAVIDROME=/disk/admin/modules/_config_/navidrome.json
PORT=8000
SERVICES="audiomuseai audiomuseaiworker audiomuseaihigh audiomuseaimaint"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS audiomuseaidb;
DROP USER IF EXISTS audiomuseaiuser;
CREATE USER audiomuseaiuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE audiomuseaidb OWNER audiomuseaiuser;
\q
EOF2
rm -rf $D
mkdir -p $D/temp $D/numba $D/backup $D/data
# The roles of the package as services, with the PostgreSQL of the box and not its embedded one. The models are in the package
cat > $D/env << EOF2
HOME=$D
APP_DATA_DIR=$D/data
TEMP_DIR=$D/temp
NUMBA_CACHE_DIR=$D/numba
BACKUP_DIR=$D/backup
RESTORE_LOG_DIR=$D/backup
DATABASE_TYPE=postgres
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_USER=audiomuseaiuser
POSTGRES_PASSWORD=${DBPASS}
POSTGRES_DB=audiomuseaidb
FLASK_BUILTIN_HTTPS=false
# The music of the module navidrome: no first screen
MEDIASERVER_TYPE=navidrome
NAVIDROME_URL=http://127.0.0.1:8122
NAVIDROME_USER=$(jq -r ".username // empty" $NAVIDROME)
NAVIDROME_PASSWORD=$(jq -r ".password // empty" $NAVIDROME)
AUDIOMUSE_USER=${CLOUDNAME}
AUDIOMUSE_PASSWORD=${PASSWD}
AI_MODEL_PROVIDER=OPENAI
OPENAI_SERVER_URL=http://127.0.0.1:8093/v1/chat/completions
OPENAI_MODEL_NAME=_chat_
OPENAI_API_KEY=${AITOKEN}
HF_HOME=$B/model/huggingface
HF_HUB_OFFLINE=1
TRANSFORMERS_OFFLINE=1
EMBEDDING_MODEL_PATH=$B/model/musicnn_embedding.onnx
PREDICTION_MODEL_PATH=$B/model/musicnn_prediction.onnx
CLAP_AUDIO_MODEL_PATH=$B/model/model_epoch_36.onnx
CLAP_TEXT_MODEL_PATH=$B/model/clap_text_model.onnx
CLAP_SAE_ENCODER_PATH=$B/model/dclap_sae_k20_d1024_best_encoder.onnx
CLAP_SAE_MODEL_PATH=$B/model/dclap_sae_k20_d1024_best_decoder.onnx
NEURAL_FINGERPRINT_MODEL_PATH=$B/model/neural_fingerprint.onnx
NEURAL_FINGERPRINT_CODEBOOK_PATH=$B/model/neural_fingerprint_pq.npz
BEAT_THIS_MODEL_PATH=$B/model/beat_this_small.onnx
LYRICS_MODEL_DIR=$B/model
LYRICS_WHISPER_MODEL_DIR=$B/model/whisper-small-onnx
SILERO_VAD_ONNX_PATH=$B/model/silero_vad.onnx
LYRICS_GTE_ONNX_PATH=$B/model/gte-multilingual-base-int8.onnx
LYRICS_GTE_TOKENIZER_DIR=$B/model/gte-multilingual-base
FPCALC=$B/fpcalc
EOF2
chown -R admin:admin $D
chmod 600 $D/env
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"audiomuseaidb\", \"dbuser\":\"audiomuseaiuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/audiomuseai.json
systemctl reset-failed $SERVICES 2> /dev/null
# The first start creates the tables
systemctl start audiomuseai.service
for I in $(seq 180); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -q "200" && break
	[ $I -eq 180 ] && echo "audiomuseai: no answer on ${PORT}"
	sleep 1
done
systemctl start $SERVICES
systemctl enable $SERVICES
chown admin:admin /disk/admin/modules/_config_/audiomuseai.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
