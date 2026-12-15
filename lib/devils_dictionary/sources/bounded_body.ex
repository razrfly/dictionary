defmodule DevilsDictionary.Sources.BoundedBody do
  @moduledoc "Fail-closed byte cap for provider HTTP bodies; never logs or retains a partial body."
  def collector(limit) when is_integer(limit) and limit > 0 do
    fn {:data, data}, {request, response} ->
      body = if(is_binary(response.body), do: response.body, else: "") <> data

      if byte_size(body) > limit do
        {:halt,
         {request, %{response | body: "", private: Map.put(response.private, :body_capped, true)}}}
      else
        {:cont, {request, %{response | body: body}}}
      end
    end
  end
end
