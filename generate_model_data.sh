file_name=$1
xxd -i $1 > model_data.hh
if [[ "$OSTYPE" == "darwin"* ]]; then
    sed -i '' "1 {s/^/const /;}" model_data.hh
else
    sed -i "1 {s/^/const /;}" model_data.hh
fi
if [[ "$OSTYPE" == "darwin"* ]]; then
    sed -i '' "$ {s/^/const /;}" model_data.hh
else
    sed -i "$ {s/^/const /;}" model_data.hh
fi
