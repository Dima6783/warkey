FROM python:3.13-slim
RUN useradd --create-home warkey && mkdir -p /app/maps && chown warkey /app/maps
WORKDIR /app
COPY server.py ./
USER warkey
ENV WARKEY_DISCOVERY=false
EXPOSE 7777
VOLUME /app/maps
CMD ["python", "server.py"]
